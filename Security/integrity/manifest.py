#!/usr/bin/env python3
"""Capa 1 - Integridad: manifiesto SHA-256 (formato compatible con sha256sum).

Uso:
  python3 manifest.py create <carpeta> [--output integrity.sha256] [--exclude patron ...]
  python3 manifest.py verify <carpeta> [--manifest integrity.sha256]
  python3 manifest.py sums <archivo> [<archivo> ...]  > SHA256SUMS

El manifiesto lista rutas relativas con '/' como separador, por lo que el
mismo archivo se verifica en Windows (Test-Manifest.ps1 / la propia app),
Linux y macOS. Los archivos de datos del usuario (config.json, Logs,
Profiles, data/) se excluyen siempre: cambian con el uso normal.
"""
import argparse
import fnmatch
import hashlib
import os
import sys

DEFAULT_EXCLUDES = [
    "integrity.sha256", "integrity.sha256.asc", "config.json", "config.json.*", "*.tmp", "*.log",
    "Logs/*", "Profiles/*", "data/*", "tests/last-results.json", "__pycache__/*", "*/__pycache__/*", "*.pyc",
    ".DS_Store", "Thumbs.db",
]


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def excluded(rel, patterns):
    return any(fnmatch.fnmatch(rel, p) or fnmatch.fnmatch(os.path.basename(rel), p) for p in patterns)


def create(folder, output="integrity.sha256", extra_excludes=()):
    patterns = DEFAULT_EXCLUDES + list(extra_excludes)
    lines = []
    for root, dirs, files in os.walk(folder):
        dirs[:] = sorted(d for d in dirs if not excluded(os.path.relpath(os.path.join(root, d), folder).replace(os.sep, "/") + "/x", patterns))
        for name in sorted(files):
            full = os.path.join(root, name)
            rel = os.path.relpath(full, folder).replace(os.sep, "/")
            if excluded(rel, patterns) or os.path.islink(full):
                continue
            lines.append("%s  %s" % (sha256(full), rel))
    out = os.path.join(folder, output)
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("# AutoClicker Secure Portable - manifiesto SHA-256 (sha256sum -c compatible)\n")
        f.write("\n".join(lines) + "\n")
    return out, len(lines)


def verify(folder, manifest="integrity.sha256"):
    path = os.path.join(folder, manifest)
    if not os.path.exists(path):
        return "NoManifest", ["No existe %s" % path], 0
    failures, checked = [], 0
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split(None, 1)
            if len(parts) != 2 or len(parts[0]) != 64:
                failures.append("Línea inválida: " + line)
                continue
            expected, rel = parts[0].lower(), parts[1].lstrip("*").strip()
            if rel.startswith("/") or ".." in rel.split("/"):
                failures.append("Ruta no permitida: " + rel)
                continue
            full = os.path.join(folder, *rel.split("/"))
            checked += 1
            if not os.path.exists(full):
                failures.append("Falta: " + rel)
            elif sha256(full) != expected:
                failures.append("Modificado: " + rel)
    return ("Ok" if not failures else "Mismatch"), failures, checked


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("create")
    c.add_argument("folder")
    c.add_argument("--output", default="integrity.sha256")
    c.add_argument("--exclude", nargs="*", default=[])
    v = sub.add_parser("verify")
    v.add_argument("folder")
    v.add_argument("--manifest", default="integrity.sha256")
    s = sub.add_parser("sums")
    s.add_argument("files", nargs="+")
    a = ap.parse_args(argv)
    if a.cmd == "create":
        out, n = create(a.folder, a.output, a.exclude)
        print("Manifiesto: %s (%d archivos)" % (out, n))
        return 0
    if a.cmd == "verify":
        status, failures, n = verify(a.folder, a.manifest)
        print("Integridad: %s (%d archivos)" % (status, n))
        for f in failures:
            print("  - " + f)
        return 0 if status == "Ok" else 1
    for f in a.files:
        print("%s  %s" % (sha256(f), os.path.basename(f)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
