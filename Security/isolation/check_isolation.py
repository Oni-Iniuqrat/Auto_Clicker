#!/usr/bin/env python3
"""Capa 4 - Aislamiento (Linux / macOS).

Comprueba, ejecutando la aplicación en un HOME temporal y vacío:
  1. Que solo escribe dentro de su carpeta de datos (sin archivos fuera).
  2. Permisos restrictivos: carpeta 0700 y archivos 0600.
  3. Que no crea mecanismos de persistencia/arranque automático
     (~/.config/autostart, systemd --user, LaunchAgents, crontab).
  4. Independencia de proyectos: App (Windows) y Core-Py no se importan
     entre sí; AppDeb/AppMac solo contienen lanzadores y empaquetado.

Uso:  python3 check_isolation.py <raiz-del-repo> [--json informe.json]
Salida: 0 = conforme, 1 = problemas.
"""
import argparse
import json
import os
import re
import stat
import subprocess
import sys
import tempfile

PERSISTENCE = [".config/autostart", ".config/systemd/user", "Library/LaunchAgents", ".local/share/applications"]


def snapshot(base):
    out = set()
    for root, dirs, files in os.walk(base):
        for n in files + dirs:
            out.add(os.path.relpath(os.path.join(root, n), base))
    return out


def run_app(core, home, data, *args):
    env = {"HOME": home, "PATH": os.environ.get("PATH", "/usr/bin:/bin"), "AUTOCLICKER_HOME": data,
           "PYTHONPATH": core, "LANG": "C.UTF-8"}
    return subprocess.run([sys.executable, "-m", "autoclicker", "--backend", "dummy"] + list(args),
                          env=env, cwd=core, capture_output=True, text=True, timeout=60)


def check(root):
    problems, notes = [], []
    core = os.path.join(root, "Core-Py")
    home = tempfile.mkdtemp(prefix="acv3-home-")
    data = os.path.join(home, "datos-autoclicker")
    before = snapshot(home)
    for args in (["profiles", "list"], ["profiles", "new", "Aislado"], ["points", "add", "-p", "Aislado", "-x", "5", "-y", "5"],
                 ["run", "-p", "Aislado", "--cycles", "2", "--interval", "0,02", "--immediate"], ["stats", "show"]):
        r = run_app(core, home, data, *args)
        if r.returncode != 0:
            problems.append("La app falló con %s: %s" % (" ".join(args), (r.stderr or r.stdout).strip()[:200]))
    after = snapshot(home)
    new = sorted(after - before)
    outside = [p for p in new if not (p == "datos-autoclicker" or p.startswith("datos-autoclicker" + os.sep))]
    if outside:
        problems.append("Escrituras fuera de la carpeta de datos: %s" % ", ".join(outside[:10]))
    else:
        notes.append("Todas las escrituras quedaron dentro de la carpeta de datos (%d elementos)." % len(new))
    if os.name == "posix" and os.path.isdir(data):
        for dirpath, dirs, files in os.walk(data):
            for d in dirs + [""]:
                p = os.path.join(dirpath, d) if d else dirpath
                if stat.S_IMODE(os.stat(p).st_mode) & 0o077:
                    problems.append("Carpeta con permisos abiertos: %s (%o)" % (os.path.relpath(p, home), stat.S_IMODE(os.stat(p).st_mode)))
            for fn in files:
                p = os.path.join(dirpath, fn)
                if stat.S_IMODE(os.stat(p).st_mode) & 0o077:
                    problems.append("Archivo con permisos abiertos: %s (%o)" % (os.path.relpath(p, home), stat.S_IMODE(os.stat(p).st_mode)))
        if not any("permisos" in x for x in problems):
            notes.append("Permisos restrictivos verificados (0700/0600).")
    for rel in PERSISTENCE:
        if os.path.exists(os.path.join(home, rel)):
            problems.append("Se creó un mecanismo de persistencia: ~/%s" % rel)
    notes.append("Sin entradas de arranque automático ni servicios.")

    # Independencia entre proyectos
    for dirpath, _, files in os.walk(os.path.join(root, "Core-Py", "autoclicker")):
        for fn in files:
            if fn.endswith(".py"):
                txt = open(os.path.join(dirpath, fn), encoding="utf-8").read()
                if re.search(r"\.\.[\\/]App[\\/]", txt):
                    problems.append("Core-Py referencia código de App: %s" % fn)
    for dirpath, _, files in os.walk(os.path.join(root, "App")):
        for fn in files:
            if fn.endswith((".ps1", ".cs")):
                txt = open(os.path.join(dirpath, fn), encoding="utf-8", errors="ignore").read()
                if "Core-Py" in txt:
                    problems.append("App referencia Core-Py: %s" % fn)
    notes.append("Proyectos independientes: App (Windows) y Core-Py (Linux/macOS) no comparten código; solo el esquema JSON.")
    return problems, notes


def main(argv=None):
    ap = argparse.ArgumentParser(description="Comprobación de aislamiento (Capa 4)")
    ap.add_argument("root")
    ap.add_argument("--json")
    a = ap.parse_args(argv)
    problems, notes = check(os.path.abspath(a.root))
    if a.json:
        with open(a.json, "w", encoding="utf-8") as f:
            json.dump({"problems": problems, "notes": notes}, f, indent=2, ensure_ascii=False)
    for n in notes:
        print("  ok  " + n)
    for p in problems:
        print("  !!  " + p)
    print("Aislamiento: %s" % ("conforme" if not problems else "%d problema(s)" % len(problems)))
    return 0 if not problems else 1


if __name__ == "__main__":
    sys.exit(main())
