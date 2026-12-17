#!/usr/bin/env bash
# =============================================================================
# AutoClicker Secure Portable v3.0 - Lanzador macOS (AppMac)
# Doble clic en Finder: abre la interfaz gráfica en Terminal.
# Desde Terminal:  ./AutoClicker.command menu   (menú de consola)
#                  ./AutoClicker.command --help (todos los comandos)
#
# IMPORTANTE: conceda a "Terminal" el permiso de Accesibilidad
# (Ajustes del Sistema > Privacidad y seguridad > Accesibilidad) y, para los
# atajos globales F6/F7/F8, también "Monitorización de entrada".
# =============================================================================
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -d "$HERE/autoclicker" ]; then
  CORE="$HERE"
elif [ -d "$HERE/../Core-Py/autoclicker" ]; then
  CORE="$(cd "$HERE/../Core-Py" && pwd)"
else
  echo "ERROR: no se encuentra el paquete 'autoclicker'." >&2
  exit 1
fi

PY=""
# Orden: Python de python.org, Homebrew (Apple Silicon e Intel), sistema.
for c in /Library/Frameworks/Python.framework/Versions/Current/bin/python3 /usr/local/bin/python3 \
         /opt/homebrew/bin/python3 python3 /usr/bin/python3; do
  if command -v "$c" >/dev/null 2>&1 && "$c" -I -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' 2>/dev/null; then
    PY="$(command -v "$c")"
    break
  fi
done
if [ -z "$PY" ]; then
  echo "ERROR: se requiere Python 3.8 o superior. Descárguelo de https://www.python.org/downloads/macos/" >&2
  read -r -p "ENTER para cerrar" _
  exit 1
fi

if [ $# -eq 0 ] || [ "${1:-}" = "gui" ]; then
  if "$PY" -I -c 'import tkinter' 2>/dev/null; then
    set -- gui
  else
    echo "Aviso: este Python no incluye Tk. Instale Python de python.org o 'brew install python-tk'. Se abre el menú."
    set -- menu
  fi
fi

"$PY" -I -B -c 'import sys; sys.path.insert(0, sys.argv.pop(1)); from autoclicker.cli import main; sys.exit(main(sys.argv[1:]))' "$CORE" "$@"
rc=$?
if [ $rc -ne 0 ]; then
  echo "La aplicación terminó con código $rc."
  read -r -p "ENTER para cerrar" _
fi
exit $rc
