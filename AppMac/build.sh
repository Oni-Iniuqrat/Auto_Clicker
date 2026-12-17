#!/usr/bin/env bash
# AutoClicker Secure Portable - construye los paquetes macOS (.app y portable .zip)
# Se puede ejecutar en macOS o Linux. Firma opcional: Security/integrity/sign-macos.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 "$ROOT/Security/distribution/build_release.py" --targets macos "$@"
