#!/usr/bin/env bash
# AutoClicker Secure Portable - construye los paquetes Linux (tar.gz portable y .deb)
# Requiere: python3; para .deb también dpkg-deb (Debian/Ubuntu).
# Los controles de seguridad de distribución (Capa 5) se aplican automáticamente.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 "$ROOT/Security/distribution/build_release.py" --targets linux "$@"
