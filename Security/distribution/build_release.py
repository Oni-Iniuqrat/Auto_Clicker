#!/usr/bin/env python3
"""Capa 5 - Distribución segura: construye los paquetes finales de las 3 versiones.

Para cada objetivo:
  1. Prepara una carpeta limpia SOLO con lo necesario (lista blanca).
  2. Verifica que no haya archivos internos (pruebas, registros, perfiles
     personales, config.json, .git, cachés) ni credenciales (Capa 2).
  3. Genera el manifiesto SHA-256 dentro del paquete (Capa 1).
  4. Empaqueta y calcula SHA256SUMS de todos los artefactos.
  5. Escribe dist/release-report.md con el resultado de cada control.

Objetivos:
  windows  -> AutoClicker-Secure-Portable-<v>-Windows.zip
  linux    -> autoclicker-secure-<v>-linux-portable.tar.gz  y  autoclicker-secure_<v>_all.deb (si hay dpkg-deb)
  macos    -> AutoClicker-Secure-<v>-macOS-app.zip  y  autoclicker-secure-<v>-macos-portable.zip

Uso:  python3 Security/distribution/build_release.py [--targets windows linux macos] [--out dist]
"""
import argparse
import datetime
import os
import shutil
import stat
import subprocess
import sys
import tarfile
import zipfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "Security", "integrity"))
sys.path.insert(0, os.path.join(ROOT, "Security", "privacy"))
import manifest  # noqa: E402
import scan_secrets  # noqa: E402

FORBIDDEN_IN_RELEASE = ["tests", ".git", "__pycache__", "Logs/*.log", "Logs/*.csv", "config.json", "data",
                        "last-results.json", ".github", "dist", "*.pyc", "*.tmp", "portable.flag.example"]


def version():
    with open(os.path.join(ROOT, "VERSION"), encoding="utf-8") as f:
        return f.read().strip()


def copytree(src, dst, ignore=None):
    shutil.copytree(src, dst, ignore=shutil.ignore_patterns("__pycache__", "*.pyc", "*.tmp", ".DS_Store", *(ignore or [])))


def write(path, text, mode=0o644):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    os.chmod(path, mode)


def check_clean(stage):
    problems = []
    for root, dirs, files in os.walk(stage):
        for n in dirs + files:
            rel = os.path.relpath(os.path.join(root, n), stage).replace(os.sep, "/")
            base = rel.split("/")[-1]
            for pat in FORBIDDEN_IN_RELEASE:
                import fnmatch
                if fnmatch.fnmatch(base, pat) or fnmatch.fnmatch(rel, pat) or fnmatch.fnmatch(rel, "*/" + pat):
                    problems.append("Archivo interno no permitido: " + rel)
    for f in scan_secrets.scan(stage):
        problems.append("Credencial/archivo secreto: %s:%s %s" % (f["file"], f["line"], f["type"]))
    return problems


def zip_dir(src_dir, zip_path):
    base = os.path.dirname(src_dir)
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(src_dir):
            dirs.sort()
            for n in sorted(files):
                full = os.path.join(root, n)
                arc = os.path.relpath(full, base)
                info = zipfile.ZipInfo(arc.replace(os.sep, "/"))
                info.date_time = (2026, 1, 1, 0, 0, 0)
                info.compress_type = zipfile.ZIP_DEFLATED
                mode = os.stat(full).st_mode
                info.external_attr = (stat.S_IFREG | (0o755 if mode & 0o111 else 0o644)) << 16
                with open(full, "rb") as fh:
                    z.writestr(info, fh.read())


def common_docs(stage, kind):
    shutil.copy2(os.path.join(ROOT, "LICENSE"), os.path.join(stage, "LICENSE"))
    shutil.copy2(os.path.join(ROOT, "docs", "USER-GUIDE.md"), os.path.join(stage, "LEEME.md"))
    write(os.path.join(stage, "VERSION.txt"), "AutoClicker Secure Portable %s (%s)\nhttps://github.com/Oni-Iniuqrat/Auto_Clicker\n" % (version(), kind))


# ----------------------------------------------------------------------------
# OBJETIVOS
# ----------------------------------------------------------------------------

def build_windows(out, v):
    name = "AutoClicker-Secure-Portable-%s-Windows" % v
    stage = os.path.join(out, "staging", name)
    copytree(os.path.join(ROOT, "App"), stage, ignore=["tests", "config.json", "*.log", "sessions.csv", "*.corrupto-*"])
    for d in ("Logs", "Profiles"):
        p = os.path.join(stage, d)
        shutil.rmtree(p, ignore_errors=True)
        os.makedirs(p)
        write(os.path.join(p, "LEEME.txt"), "Carpeta de datos del usuario (%s). Se llena con el uso.\r\n" % d)
    os.makedirs(os.path.join(stage, "Ejemplos"))
    for f in os.listdir(os.path.join(ROOT, "shared", "profiles")):
        shutil.copy2(os.path.join(ROOT, "shared", "profiles", f), os.path.join(stage, "Ejemplos", f))
    common_docs(stage, "Windows")
    return stage, [(stage, os.path.join(out, name + ".zip"), "zip")]


def stage_core(dst):
    copytree(os.path.join(ROOT, "Core-Py", "autoclicker"), os.path.join(dst, "autoclicker"))


def build_linux(out, v):
    artifacts = []
    name = "autoclicker-secure-%s-linux" % v
    stage = os.path.join(out, "staging", name)
    os.makedirs(stage)
    stage_core(stage)
    shutil.copy2(os.path.join(ROOT, "AppDeb", "autoclicker.sh"), os.path.join(stage, "autoclicker.sh"))
    os.chmod(os.path.join(stage, "autoclicker.sh"), 0o755)
    write(os.path.join(stage, "portable.flag"), "Modo portable: los datos se guardan en ./data junto a la aplicación.\n")
    os.makedirs(os.path.join(stage, "share"))
    shutil.copy2(os.path.join(ROOT, "shared", "icon.svg"), os.path.join(stage, "share", "autoclicker-secure.svg"))
    shutil.copy2(os.path.join(ROOT, "AppDeb", "packaging", "autoclicker-secure.desktop"), os.path.join(stage, "share", "autoclicker-secure.desktop"))
    common_docs(stage, "Linux portable")
    artifacts.append((stage, os.path.join(out, name + "-portable.tar.gz"), "tar"))

    # Paquete .deb (instalación del sistema; datos en ~/.config/autoclicker-secure)
    deb_root = os.path.join(out, "staging", "deb", "autoclicker-secure_%s_all" % v)
    opt = os.path.join(deb_root, "opt", "autoclicker-secure")
    os.makedirs(opt)
    stage_core(opt)
    shutil.copy2(os.path.join(ROOT, "AppDeb", "autoclicker.sh"), os.path.join(opt, "autoclicker.sh"))
    os.chmod(os.path.join(opt, "autoclicker.sh"), 0o755)
    shutil.copy2(os.path.join(ROOT, "LICENSE"), os.path.join(opt, "LICENSE"))
    write(os.path.join(deb_root, "usr", "bin", "autoclicker-secure"),
          "#!/bin/sh\nexec /opt/autoclicker-secure/autoclicker.sh \"$@\"\n", 0o755)
    os.makedirs(os.path.join(deb_root, "usr", "share", "applications"))
    shutil.copy2(os.path.join(ROOT, "AppDeb", "packaging", "autoclicker-secure.desktop"),
                 os.path.join(deb_root, "usr", "share", "applications", "autoclicker-secure.desktop"))
    icon_dir = os.path.join(deb_root, "usr", "share", "icons", "hicolor", "scalable", "apps")
    os.makedirs(icon_dir)
    shutil.copy2(os.path.join(ROOT, "shared", "icon.svg"), os.path.join(icon_dir, "autoclicker-secure.svg"))
    doc = os.path.join(deb_root, "usr", "share", "doc", "autoclicker-secure")
    os.makedirs(doc)
    shutil.copy2(os.path.join(ROOT, "LICENSE"), os.path.join(doc, "copyright"))
    shutil.copy2(os.path.join(ROOT, "docs", "USER-GUIDE.md"), os.path.join(doc, "LEEME.md"))
    manifest.create(opt)
    size_kb = sum(os.path.getsize(os.path.join(r, f)) for r, _, fs in os.walk(deb_root) for f in fs) // 1024 + 1
    with open(os.path.join(ROOT, "AppDeb", "packaging", "control.template"), encoding="utf-8") as f:
        control = f.read().replace("@VERSION@", v).replace("@SIZE@", str(size_kb))
    write(os.path.join(deb_root, "DEBIAN", "control"), control)
    for r, ds, fs in os.walk(deb_root):
        for d in ds:
            os.chmod(os.path.join(r, d), 0o755)
    artifacts.append((deb_root, os.path.join(out, "autoclicker-secure_%s_all.deb" % v), "deb"))
    return stage, artifacts


def build_macos(out, v):
    artifacts = []
    app = os.path.join(out, "staging", "macos-app", "AutoClicker Secure.app")
    res = os.path.join(app, "Contents", "Resources")
    os.makedirs(os.path.join(app, "Contents", "MacOS"))
    os.makedirs(res)
    stage_core(res)
    shutil.copy2(os.path.join(ROOT, "AppMac", "packaging", "launcher.sh"), os.path.join(app, "Contents", "MacOS", "AutoClickerSecure"))
    os.chmod(os.path.join(app, "Contents", "MacOS", "AutoClickerSecure"), 0o755)
    with open(os.path.join(ROOT, "AppMac", "packaging", "Info.plist"), encoding="utf-8") as f:
        write(os.path.join(app, "Contents", "Info.plist"), f.read().replace("@VERSION@", v))
    shutil.copy2(os.path.join(ROOT, "LICENSE"), os.path.join(res, "LICENSE"))
    shutil.copy2(os.path.join(ROOT, "shared", "icon.svg"), os.path.join(res, "AppIcon.svg"))
    _try_icns(os.path.join(ROOT, "shared", "icon.svg"), os.path.join(res, "AppIcon.icns"))
    manifest.create(res)
    artifacts.append((app, os.path.join(out, "AutoClicker-Secure-%s-macOS-app.zip" % v), "zip-app"))

    name = "autoclicker-secure-%s-macos-portable" % v
    stage = os.path.join(out, "staging", name)
    os.makedirs(stage)
    stage_core(stage)
    for f, mode in (("AutoClicker.command", 0o755),):
        shutil.copy2(os.path.join(ROOT, "AppMac", f), os.path.join(stage, f))
        os.chmod(os.path.join(stage, f), mode)
    write(os.path.join(stage, "portable.flag"), "Modo portable: los datos se guardan en ./data junto a la aplicación.\n")
    common_docs(stage, "macOS portable")
    artifacts.append((stage, os.path.join(out, name + ".zip"), "zip"))
    return stage, artifacts


def _try_icns(svg, icns):
    """Solo en macOS con herramientas del sistema (sips/iconutil). Opcional."""
    if sys.platform != "darwin" or not shutil.which("iconutil") or not shutil.which("qlmanage"):
        return
    tmp = icns + ".iconset"
    os.makedirs(tmp, exist_ok=True)
    try:
        subprocess.run(["qlmanage", "-t", "-s", "1024", "-o", tmp, svg], check=True, capture_output=True)
        png = os.path.join(tmp, os.path.basename(svg) + ".png")
        for s in (16, 32, 128, 256, 512):
            subprocess.run(["sips", "-z", str(s), str(s), png, "--out", os.path.join(tmp, "icon_%dx%d.png" % (s, s))], check=True, capture_output=True)
        os.remove(png)
        subprocess.run(["iconutil", "-c", "icns", tmp, "-o", icns], check=True, capture_output=True)
    except (subprocess.CalledProcessError, OSError):
        pass
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


# ----------------------------------------------------------------------------

def package(src, dst, kind):
    if kind in ("zip", "zip-app"):
        zip_dir(src, dst)
    elif kind == "tar":
        with tarfile.open(dst, "w:gz") as t:
            t.add(src, arcname=os.path.basename(src), filter=lambda ti: _tar_filter(ti))
    elif kind == "deb":
        if not shutil.which("dpkg-deb"):
            return "omitido: dpkg-deb no disponible (ejecute en Linux Debian/Ubuntu)"
        subprocess.run(["dpkg-deb", "--root-owner-group", "--build", src, dst], check=True, capture_output=True)
    return "ok"


def _tar_filter(ti):
    ti.uid = ti.gid = 0
    ti.uname = ti.gname = "root"
    ti.mtime = 1767225600
    return ti


def main(argv=None):
    ap = argparse.ArgumentParser(description="Construcción de paquetes de distribución (Capa 5)")
    ap.add_argument("--targets", nargs="*", default=["windows", "linux", "macos"], choices=["windows", "linux", "macos"])
    ap.add_argument("--out", default=os.path.join(ROOT, "dist"))
    a = ap.parse_args(argv)
    v = version()
    out = os.path.abspath(a.out)
    shutil.rmtree(os.path.join(out, "staging"), ignore_errors=True)
    os.makedirs(out, exist_ok=True)
    report = ["# Informe de distribución - AutoClicker Secure Portable %s" % v, "",
              "Fecha (UTC): %s" % datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M"), ""]
    builders = {"windows": build_windows, "linux": build_linux, "macos": build_macos}
    failed = False
    produced = []
    for t in a.targets:
        report.append("## %s" % t.capitalize())
        stage, arts = builders[t](out, v)
        for src, dst, kind in arts:
            if kind not in ("deb", "zip-app"):
                manifest.create(src)
            problems = check_clean(src)
            if problems:
                failed = True
                report.append("- **BLOQUEADO** `%s`:" % os.path.basename(dst))
                report += ["  - %s" % p for p in problems]
                continue
            status = package(src, dst, kind)
            n_files = sum(len(fs) for _, _, fs in os.walk(src))
            report.append("- `%s` — %s (%d archivos; sin credenciales ni archivos internos; manifiesto SHA-256 incluido)" % (
                os.path.basename(dst), status, n_files))
            if status == "ok":
                produced.append(dst)
        report.append("")
    sums = os.path.join(out, "SHA256SUMS")
    with open(sums, "w", encoding="utf-8", newline="\n") as f:
        for p in produced:
            f.write("%s  %s\n" % (manifest.sha256(p), os.path.basename(p)))
    report += ["## SHA256SUMS", "", "```"] + open(sums, encoding="utf-8").read().splitlines() + ["```", "",
               "Firma opcional: Security/integrity/sign-linux.sh (GPG), Sign-Windows.ps1 (Authenticode), sign-macos.sh (codesign)."]
    with open(os.path.join(out, "release-report.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(report) + "\n")
    print("\n".join(report))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
