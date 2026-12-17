#!/usr/bin/env bash
# =============================================================================
# AutoClicker Secure Portable v3.0 - Lanzador Linux (AppDeb)
#
#   ./autoclicker.sh              Interfaz gráfica (Tk)
#   ./autoclicker.sh menu         Menú de consola (opciones numéricas, 0 = regresar)
#   ./autoclicker.sh run -p Pruebas --cycles 5 --interval 0,5
#   ./autoclicker.sh --help       Todos los comandos
#
# Funciona desde el repositorio (usa ../Core-Py) o desde el paquete portable
# o instalado (usa ./autoclicker). Python se ejecuta en modo aislado (-I):
# no carga módulos del directorio actual ni variables PYTHON*.
# =============================================================================
set -u
SELF="$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || echo "${BASH_SOURCE[0]}")"
HERE="$(cd "$(dirname "$SELF")" && pwd)"

if [ -d "$HERE/autoclicker" ]; then
  CORE="$HERE"
elif [ -d "$HERE/../Core-Py/autoclicker" ]; then
  CORE="$(cd "$HERE/../Core-Py" && pwd)"
else
  echo "ERROR: no se encuentra el paquete 'autoclicker' junto al lanzador." >&2
  exit 1
fi

PY=""
for c in python3 python3.13 python3.12 python3.11 python3.10 python3.9 python3.8; do
  if command -v "$c" >/dev/null 2>&1 && "$c" -I -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' 2>/dev/null; then
    PY="$(command -v "$c")"
    break
  fi
done
if [ -z "$PY" ]; then
  echo "ERROR: se requiere Python 3.8 o superior. Instálelo con: sudo apt install python3 python3-tk" >&2
  exit 1
fi

# Sin argumentos (o 'gui'): comprobar entorno gráfico y Tk; si faltan, usar el menú.
if [ $# -eq 0 ] || [ "${1:-}" = "gui" ]; then
  if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
    echo "Aviso: no hay sesión gráfica. Se abre el menú de consola."
    set -- menu
  elif ! "$PY" -I -c 'import tkinter' 2>/dev/null; then
    echo "Aviso: falta Tk para la interfaz gráfica (sudo apt install python3-tk). Se abre el menú de consola."
    set -- menu
  else
    set -- gui
  fi
fi

exec "$PY" -I -B -c 'import sys; sys.path.insert(0, sys.argv.pop(1)); from autoclicker.cli import main; sys.exit(main(sys.argv[1:]))' "$CORE" "$@"
