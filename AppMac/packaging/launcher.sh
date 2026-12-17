#!/usr/bin/env bash
# AutoClicker Secure.app - ejecutable del paquete (Contents/MacOS/AutoClickerSecure)
# Datos del usuario en: ~/Library/Application Support/AutoClicker Secure
set -u
RES="$(cd "$(dirname "${BASH_SOURCE[0]}")/../Resources" && pwd)"
PY=""
for c in /Library/Frameworks/Python.framework/Versions/Current/bin/python3 /usr/local/bin/python3 \
         /opt/homebrew/bin/python3 /usr/bin/python3; do
  if [ -x "$c" ] && "$c" -I -c 'import sys, tkinter; sys.exit(0 if sys.version_info >= (3, 8) else 1)' 2>/dev/null; then
    PY="$c"
    break
  fi
done
if [ -z "$PY" ]; then
  /usr/bin/osascript -e 'display alert "AutoClicker Secure" message "Se requiere Python 3.8 o superior con Tk. Instálelo desde python.org y vuelva a abrir la aplicación." as critical' >/dev/null 2>&1
  exit 1
fi
exec "$PY" -I -B -c 'import sys; sys.path.insert(0, sys.argv.pop(1)); from autoclicker.cli import main; sys.exit(main(sys.argv[1:]))' "$RES" gui
