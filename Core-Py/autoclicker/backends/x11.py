"""Backend Linux X11 mediante ctypes (libX11 + libXtst [+ libXinerama]).

No requiere paquetes de Python. Requiere los paquetes del sistema
libx11-6 y libxtst6 (presentes en cualquier escritorio X11/XWayland).
En sesiones Wayland nativas solo afecta a ventanas XWayland: use el
backend 'ydotool' en ese caso.
"""
import ctypes
import ctypes.util
import os
import threading
from typing import List, Tuple

from .base import Backend, BackendError, Monitor

_BUTTONS = {"Left": 1, "Middle": 2, "Right": 3}
_BUTTON_MASKS = {"Left": 1 << 8, "Middle": 1 << 9, "Right": 1 << 10}
_KEYSYMS = {
    "F1": 0xFFBE, "F2": 0xFFBF, "F3": 0xFFC0, "F4": 0xFFC1, "F5": 0xFFC2, "F6": 0xFFC3,
    "F7": 0xFFC4, "F8": 0xFFC5, "F9": 0xFFC6, "F10": 0xFFC7, "F11": 0xFFC8, "F12": 0xFFC9,
    "Pause": 0xFF13, "ScrollLock": 0xFF14, "Insert": 0xFF63, "Home": 0xFF50, "End": 0xFF57,
    "PageUp": 0xFF55, "PageDown": 0xFF56, "Escape": 0xFF1B,
}


class _XineramaScreenInfo(ctypes.Structure):
    _fields_ = [("screen_number", ctypes.c_int), ("x_org", ctypes.c_short), ("y_org", ctypes.c_short),
                ("width", ctypes.c_short), ("height", ctypes.c_short)]


def _load(name: str):
    path = ctypes.util.find_library(name)
    candidates = [path] if path else []
    candidates += ["lib%s.so.6" % name, "lib%s.so.1" % name, "lib%s.so" % name]
    for c in candidates:
        if not c:
            continue
        try:
            return ctypes.CDLL(c)
        except OSError:
            continue
    return None


class X11Backend(Backend):
    name = "x11"

    def __init__(self):
        self._lock = threading.RLock()
        self._dpy = None
        self._x = _load("X11")
        self._xtst = _load("Xtst")
        self._xin = _load("Xinerama")
        self._keycodes = {}
        self._error = ""
        if self._x is None:
            self._error = "No se encontró libX11 (instale libx11-6)."
            return
        if self._xtst is None:
            self._error = "No se encontró libXtst (instale libxtst6)."
            return
        if not os.environ.get("DISPLAY"):
            self._error = "La variable DISPLAY no está definida (¿sesión gráfica X11?)."
            return
        x = self._x
        x.XInitThreads.restype = ctypes.c_int
        x.XOpenDisplay.argtypes = [ctypes.c_char_p]
        x.XOpenDisplay.restype = ctypes.c_void_p
        x.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
        x.XDefaultRootWindow.restype = ctypes.c_ulong
        x.XDefaultScreen.argtypes = [ctypes.c_void_p]
        x.XDisplayWidth.argtypes = [ctypes.c_void_p, ctypes.c_int]
        x.XDisplayHeight.argtypes = [ctypes.c_void_p, ctypes.c_int]
        x.XQueryPointer.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(ctypes.c_ulong),
                                    ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_int),
                                    ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int),
                                    ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_uint)]
        x.XWarpPointer.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_int, ctypes.c_int,
                                   ctypes.c_uint, ctypes.c_uint, ctypes.c_int, ctypes.c_int]
        x.XFlush.argtypes = [ctypes.c_void_p]
        x.XSync.argtypes = [ctypes.c_void_p, ctypes.c_int]
        x.XQueryKeymap.argtypes = [ctypes.c_void_p, ctypes.c_char * 32]
        x.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
        x.XKeysymToKeycode.restype = ctypes.c_ubyte
        x.XCloseDisplay.argtypes = [ctypes.c_void_p]
        x.XFree.argtypes = [ctypes.c_void_p]
        self._xtst.XTestFakeButtonEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_int, ctypes.c_ulong]
        self._xtst.XTestQueryExtension.argtypes = [ctypes.c_void_p] + [ctypes.POINTER(ctypes.c_int)] * 4
        x.XInitThreads()
        self._dpy = x.XOpenDisplay(None)
        if not self._dpy:
            self._error = "No se pudo abrir la pantalla X11 (%s)." % os.environ.get("DISPLAY")
            return
        a, b, c, d = (ctypes.c_int() for _ in range(4))
        if not self._xtst.XTestQueryExtension(self._dpy, ctypes.byref(a), ctypes.byref(b), ctypes.byref(c), ctypes.byref(d)):
            self._error = "El servidor X no ofrece la extensión XTEST."
            return
        self._root = x.XDefaultRootWindow(self._dpy)
        self._screen = x.XDefaultScreen(self._dpy)
        if self._xin is not None:
            self._xin.XineramaIsActive.argtypes = [ctypes.c_void_p]
            self._xin.XineramaQueryScreens.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int)]
            self._xin.XineramaQueryScreens.restype = ctypes.POINTER(_XineramaScreenInfo)

    def availability(self) -> Tuple[bool, str]:
        if self._error:
            return False, self._error
        note = ""
        if os.environ.get("XDG_SESSION_TYPE", "").lower() == "wayland":
            note = " (sesión Wayland: solo afecta a ventanas XWayland; considere el backend ydotool)"
        return True, "X11/XTEST en %s%s" % (os.environ.get("DISPLAY"), note)

    def _require(self):
        if self._error or not self._dpy:
            raise BackendError(self._error or "Backend X11 no inicializado.")

    def position(self) -> Tuple[int, int]:
        self._require()
        with self._lock:
            r, c = ctypes.c_ulong(), ctypes.c_ulong()
            rx, ry, wx, wy = (ctypes.c_int() for _ in range(4))
            m = ctypes.c_uint()
            self._x.XQueryPointer(self._dpy, self._root, ctypes.byref(r), ctypes.byref(c), ctypes.byref(rx),
                                  ctypes.byref(ry), ctypes.byref(wx), ctypes.byref(wy), ctypes.byref(m))
            return rx.value, ry.value

    def _mask(self) -> int:
        with self._lock:
            r, c = ctypes.c_ulong(), ctypes.c_ulong()
            rx, ry, wx, wy = (ctypes.c_int() for _ in range(4))
            m = ctypes.c_uint()
            self._x.XQueryPointer(self._dpy, self._root, ctypes.byref(r), ctypes.byref(c), ctypes.byref(rx),
                                  ctypes.byref(ry), ctypes.byref(wx), ctypes.byref(wy), ctypes.byref(m))
            return m.value

    def move(self, x: int, y: int) -> None:
        self._require()
        with self._lock:
            self._x.XWarpPointer(self._dpy, 0, self._root, 0, 0, 0, 0, int(x), int(y))
            self._x.XSync(self._dpy, 0)

    def press(self, button: str) -> None:
        self._require()
        with self._lock:
            self._xtst.XTestFakeButtonEvent(self._dpy, _BUTTONS.get(button, 1), 1, 0)
            self._x.XFlush(self._dpy)

    def release(self, button: str) -> None:
        self._require()
        with self._lock:
            self._xtst.XTestFakeButtonEvent(self._dpy, _BUTTONS.get(button, 1), 0, 0)
            self._x.XSync(self._dpy, 0)

    def is_button_down(self, button: str) -> bool:
        if self._error:
            return False
        return bool(self._mask() & _BUTTON_MASKS.get(button, 0))

    def is_key_down(self, key: str) -> bool:
        if self._error or key not in _KEYSYMS:
            return False
        with self._lock:
            kc = self._keycodes.get(key)
            if kc is None:
                kc = self._x.XKeysymToKeycode(self._dpy, _KEYSYMS[key])
                self._keycodes[key] = kc
            if not kc:
                return False
            buf = (ctypes.c_char * 32)()
            self._x.XQueryKeymap(self._dpy, buf)
            return bool(ord(buf[kc // 8]) & (1 << (kc % 8)))

    def monitors(self) -> List[Monitor]:
        if self._error:
            return []
        with self._lock:
            mons = []
            if self._xin is not None and self._xin.XineramaIsActive(self._dpy):
                n = ctypes.c_int()
                info = self._xin.XineramaQueryScreens(self._dpy, ctypes.byref(n))
                if info:
                    for i in range(n.value):
                        s = info[i]
                        mons.append(Monitor(index=i + 1, x=s.x_org, y=s.y_org, width=s.width, height=s.height,
                                            primary=(i == 0), name="Xinerama-%d" % s.screen_number))
                    self._x.XFree(info)
            if not mons:
                w = self._x.XDisplayWidth(self._dpy, self._screen)
                h = self._x.XDisplayHeight(self._dpy, self._screen)
                mons.append(Monitor(index=1, x=0, y=0, width=w, height=h, primary=True, name="X11"))
            return mons

    def close(self) -> None:
        with self._lock:
            if self._dpy:
                self._x.XCloseDisplay(self._dpy)
                self._dpy = None
