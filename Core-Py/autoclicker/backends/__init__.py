"""Selección del backend de entrada según el sistema operativo."""
import os
import sys
from typing import Tuple

from .base import Backend, BackendError, Monitor

__all__ = ["Backend", "BackendError", "Monitor", "create", "detect_name"]


def detect_name() -> str:
    if sys.platform == "darwin":
        return "macos"
    if sys.platform.startswith("linux") or "bsd" in sys.platform:
        session = os.environ.get("XDG_SESSION_TYPE", "").lower()
        if session == "wayland" and not os.environ.get("DISPLAY"):
            return "ydotool"
        return "x11"
    return "dummy"


def create(name: str = "auto") -> Tuple[Backend, str]:
    """Crea el backend pedido. Devuelve (backend, mensaje)."""
    if name in (None, "", "auto"):
        name = detect_name()
    if name == "x11":
        from .x11 import X11Backend
        b = X11Backend()
    elif name == "macos":
        from .macos import MacOSBackend
        b = MacOSBackend()
    elif name == "ydotool":
        from .ydotool import YdotoolBackend
        b = YdotoolBackend(_wayland_size_hint())
    elif name == "dummy":
        from .dummy import DummyBackend
        b = DummyBackend()
    else:
        raise BackendError("Backend desconocido: %s" % name)
    ok, msg = b.availability()
    return b, ("" if ok else "NO DISPONIBLE: ") + msg


def _wayland_size_hint() -> Tuple[int, int]:
    """Tamaño de pantalla para validar coordenadas en Wayland (variable opcional)."""
    raw = os.environ.get("AUTOCLICKER_SCREEN", "")
    try:
        w, h = raw.lower().split("x")
        return int(w), int(h)
    except ValueError:
        return (0, 0)
