#!/usr/bin/env python3
"""Capa de seguridad - ejecuta todos los controles y genera un informe.

  Capa 1 Integridad   : manifiestos SHA-256 de los paquetes en dist/ (si existen)
  Capa 2 Privacidad   : credenciales y archivos secretos en el repositorio
  Capa 3 Conexiones   : APIs de red, dominios y proveedores de IA en el código
  Capa 4 Aislamiento  : escrituras, permisos y persistencia (Linux/macOS)
  Capa 5 Distribución : paquetes limpios (con --build construye dist/)

Uso:  python3 Security/run_all.py [--build] [--report Security/reports]
En Windows complemente con:  Security/run_all.ps1
Salida: 0 = todo conforme.
"""
import argparse
import datetime
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


def run(label, cmd):
    print("\n== %s ==" % label)
    r = subprocess.run([sys.executable] + cmd, cwd=ROOT, capture_output=True, text=True)
    out = (r.stdout + r.stderr).strip()
    print(out)
    return {"control": label, "ok": r.returncode == 0, "output": out}


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--build", action="store_true", help="construir dist/ y verificarlo (Capa 5 + Capa 1)")
    ap.add_argument("--report", default=os.path.join(HERE, "reports"))
    a = ap.parse_args(argv)
    os.makedirs(a.report, exist_ok=True)
    results = [
        run("Capa 2 - Privacidad (repositorio)", [os.path.join(HERE, "privacy", "scan_secrets.py"), ROOT,
                                                  "--allow", os.path.join("Security", "privacy", "scan_secrets.py")]),
        run("Capa 3 - Control de conexiones", [os.path.join(HERE, "network", "audit_connections.py"), ROOT,
                                               "--json", os.path.join(a.report, "network.json")]),
    ]
    if os.name == "posix":
        results.append(run("Capa 4 - Aislamiento", [os.path.join(HERE, "isolation", "check_isolation.py"), ROOT,
                                                     "--json", os.path.join(a.report, "isolation.json")]))
    if a.build:
        results.append(run("Capa 5 - Distribución segura", [os.path.join(HERE, "distribution", "build_release.py")]))
    dist = os.path.join(ROOT, "dist", "staging")
    if os.path.isdir(dist):
        for name in sorted(os.listdir(dist)):
            p = os.path.join(dist, name)
            if os.path.exists(os.path.join(p, "integrity.sha256")):
                results.append(run("Capa 1 - Integridad %s" % name, [os.path.join(HERE, "integrity", "manifest.py"), "verify", p]))
    ok = all(r["ok"] for r in results)
    lines = ["# Informe de seguridad - AutoClicker Secure Portable", "",
             "Fecha (UTC): %s" % datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M"), "",
             "| Control | Resultado |", "|---|---|"]
    lines += ["| %s | %s |" % (r["control"], "Conforme" if r["ok"] else "**REVISAR**") for r in results]
    lines += [""] + ["## %s\n\n```\n%s\n```\n" % (r["control"], r["output"]) for r in results]
    with open(os.path.join(a.report, "security-report.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    with open(os.path.join(a.report, "security-report.json"), "w", encoding="utf-8") as f:
        json.dump(results, f, indent=2, ensure_ascii=False)
    print("\nResultado global: %s. Informe: %s" % ("CONFORME" if ok else "REVISAR", os.path.join(a.report, "security-report.md")))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
