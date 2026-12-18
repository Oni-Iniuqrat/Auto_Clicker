#!/usr/bin/env python3
"""Capa 2/3 - Permisos del APK de Android.

Lee la salida de `aapt2 dump permissions <apk>` y falla si el APK declara cualquier
<uses-permission> fuera de la lista permitida (por defecto: ninguno). La app solo
necesita el servicio de accesibilidad, que no es un <uses-permission>.

Uso:  aapt2 dump permissions app.apk | python3 check_apk_permissions.py [--allow PERM ...]
"""
import argparse
import re
import sys


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--allow", nargs="*", default=[])
    a = ap.parse_args(argv)
    text = sys.stdin.read()
    used = re.findall(r"uses-permission(?:-sdk-23)?: name='([^']+)'", text)
    bad = [p for p in used if p not in a.allow]
    print("Permisos declarados: %s" % (", ".join(used) if used else "ninguno"))
    if bad:
        print("NO PERMITIDOS: " + ", ".join(bad))
        return 1
    print("Conforme: sin permisos invasivos (Internet, almacenamiento, ubicación, cámara...).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
