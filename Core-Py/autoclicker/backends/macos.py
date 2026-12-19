"""Backend macOS mediante ctypes (CoreGraphics / ApplicationServices).

No requiere PyObjC. macOS exige conceder a la aplicación que ejecuta
Python (Terminal, iTerm o AutoClicker.app) el permiso:
  Ajustes del Sistema > Privacidad y seguridad > Accesibilidad
y, para leer las teclas globales F6/F7/F8, también:
  Privacidad y seguridad > Monitorización de entrada.
Sin esos permisos macOS descarta los eventos sin informar de error.
Las coordenadas son puntos (no píxeles) en el espacio global de pantallas,
con origen en la esquina superior izquierda de la pantalla principal; los
monitores a la izquierda o arriba tienen coordenadas negativas.
"""
import ctypes
import ctypes.util
import threading
import time
from typing import List, Tuple

from .base import Backend, BackendError, Monitor

# Tipos de evento y botones de CGEvent
_DOWN = {"Left": 1, "Right": 3, "Middle": 25}
_UP = {"Left": 2, "Right": 4, "Middle": 26}
_CGBUTTON = {"Left": 0, "Right": 1, "Middle": 2}
_MOUSE_MOVED = 5
_CLICK_STATE_FIELD = 1          # kCGMouseEventClickState
_HID_TAP = 0                    # kCGHIDEventTap
_DRAGGED = {"Left": 6, "Right": 7, "Middle": 27}  # kCGEventLeft/Right/OtherMouseDragged
_COMBINED_STATE = 0             # kCGEventSourceStateCombinedSessionState
_KEYCODES = {
    "F1": 122, "F2": 120, "F3": 99, "F4": 118, "F5": 96, "F6": 97, "F7": 98, "F8": 100,
    "F9": 101, "F10": 109, "F11": 103, "F12": 111, "Escape": 53, "Home": 115, "End": 119,
    "PageUp": 116, "PageDown": 121, "Insert": 114, "Pause": 113, "ScrollLock": 107,
}


class CGPoint(ctypes.Structure):
    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]


class CGSize(ctypes.Structure):
    _fields_ = [("width", ctypes.c_double), ("height", ctypes.c_double)]


class CGRect(ctypes.Structure):
    _fields_ = [("origin", CGPoint), ("size", CGSize)]


class MacOSBackend(Backend):
    name = "macos"

    def __init__(self):
        self._lock = threading.RLock()
        self._error = ""
        try:
            self._cg = ctypes.cdll.LoadLibrary(
                "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
            self._cf = ctypes.cdll.LoadLibrary(
                "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
        except OSError as exc:
            self._error = "No se pudo cargar CoreGraphics: %s" % exc
            return
        cg = self._cg
        cg.CGEventCreate.argtypes = [ctypes.c_void_p]
        cg.CGEventCreate.restype = ctypes.c_void_p
        cg.CGEventGetLocation.argtypes = [ctypes.c_void_p]
        cg.CGEventGetLocation.restype = CGPoint
        cg.CGEventCreateMouseEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint32, CGPoint, ctypes.c_uint32]
        cg.CGEventCreateMouseEvent.restype = ctypes.c_void_p
        cg.CGEventSetIntegerValueField.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_int64]
        cg.CGEventPost.argtypes = [ctypes.c_uint32, ctypes.c_void_p]
        cg.CGWarpMouseCursorPosition.argtypes = [CGPoint]
        cg.CGWarpMouseCursorPosition.restype = ctypes.c_int32
        cg.CGAssociateMouseAndMouseCursorPosition.argtypes = [ctypes.c_bool]
        cg.CGEventSourceKeyState.argtypes = [ctypes.c_int32, ctypes.c_uint16]
        cg.CGEventSourceKeyState.restype = ctypes.c_bool
        cg.CGEventSourceButtonState.argtypes = [ctypes.c_int32, ctypes.c_uint32]
        cg.CGEventSourceButtonState.restype = ctypes.c_bool
        cg.CGGetActiveDisplayList.argtypes = [ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint32)]
        cg.CGMainDisplayID.restype = ctypes.c_uint32
        cg.CGDisplayBounds.argtypes = [ctypes.c_uint32]
        cg.CGDisplayBounds.restype = CGRect
        cg.CGDisplayPixelsWide.argtypes = [ctypes.c_uint32]
        cg.CGDisplayPixelsWide.restype = ctypes.c_size_t
        try:
            cg.AXIsProcessTrusted.restype = ctypes.c_bool
        except AttributeError:
            pass
        self._cf.CFRelease.argtypes = [ctypes.c_void_p]

    # -- utilidades ---------------------------------------------------------
    def _require(self):
        if self._error:
            raise BackendError(self._error)

    def accessibility_trusted(self) -> bool:
        try:
            return bool(self._cg.AXIsProcessTrusted())
        except Exception:  # noqa: BLE001
            return True

    def availability(self) -> Tuple[bool, str]:
        if self._error:
            return False, self._error
        if not self.accessibility_trusted():
            return True, ("CoreGraphics disponible, pero SIN permiso de Accesibilidad: los clics serán "
                          "ignorados. Concédalo en Ajustes del Sistema > Privacidad y seguridad > Accesibilidad.")
        return True, "CoreGraphics (Quartz) con permiso de Accesibilidad"

    def _post_mouse(self, event_type: int, x: float, y: float, button: str, click_state: int = 0):
        ev = self._cg.CGEventCreateMouseEvent(None, event_type, CGPoint(x, y), _CGBUTTON.get(button, 0))
        if not ev:
            raise BackendError("CGEventCreateMouseEvent falló.")
        try:
            if click_state:
                self._cg.CGEventSetIntegerValueField(ev, _CLICK_STATE_FIELD, click_state)
            self._cg.CGEventPost(_HID_TAP, ev)
        finally:
            self._cf.CFRelease(ev)

    # -- interfaz -----------------------------------------------------------
    def position(self) -> Tuple[int, int]:
        self._require()
        with self._lock:
            ev = self._cg.CGEventCreate(None)
            try:
                p = self._cg.CGEventGetLocation(ev)
            finally:
                self._cf.CFRelease(ev)
            return int(round(p.x)), int(round(p.y))

    def move(self, x: int, y: int) -> None:
        self._require()
        with self._lock:
            self._cg.CGWarpMouseCursorPosition(CGPoint(float(x), float(y)))
            self._cg.CGAssociateMouseAndMouseCursorPosition(True)
            self._post_mouse(_MOUSE_MOVED, float(x), float(y), "Left")

    def press(self, button: str, click_state: int = 1) -> None:
        self._require()
        with self._lock:
            x, y = self.position()
            self._post_mouse(_DOWN.get(button, 1), x, y, button, click_state)

    def release(self, button: str, click_state: int = 1) -> None:
        self._require()
        with self._lock:
            x, y = self.position()
            self._post_mouse(_UP.get(button, 2), x, y, button, click_state)

    def drag(self, button: str, x1: int, y1: int, x2: int, y2: int, ms: int) -> int:
        """Arrastre: macOS requiere eventos *Dragged* (no MouseMoved) mientras el botón está pulsado."""
        self.move(x1, y1)
        self.press(button, 1)
        try:
            steps = max(2, ms // 10)
            t0 = time.monotonic()
            for i in range(1, steps + 1):
                t = i / steps
                x, y = float(x1 + round((x2 - x1) * t)), float(y1 + round((y2 - y1) * t))
                with self._lock:
                    self._post_mouse(_DRAGGED.get(button, 6), x, y, button)
                rest = ms * t / 1000.0 - (time.monotonic() - t0)
                if rest > 0:
                    time.sleep(rest)
        finally:
            with self._lock:
                self._post_mouse(_UP.get(button, 2), float(x2), float(y2), button, 1)
        return 1

    def click(self, button: str = "Left", double: bool = False, gap_ms: int = 80) -> int:
        """macOS reconoce el doble clic por el campo clickState (1 y luego 2)."""
        self.press(button, 1)
        self.release(button, 1)
        if not double:
            return 1
        if gap_ms > 0:
            time.sleep(gap_ms / 1000.0)
        self.press(button, 2)
        self.release(button, 2)
        return 2

    def is_button_down(self, button: str) -> bool:
        if self._error:
            return False
        return bool(self._cg.CGEventSourceButtonState(_COMBINED_STATE, _CGBUTTON.get(button, 0)))

    def is_key_down(self, key: str) -> bool:
        if self._error or key not in _KEYCODES:
            return False
        return bool(self._cg.CGEventSourceKeyState(_COMBINED_STATE, _KEYCODES[key]))

    def monitors(self) -> List[Monitor]:
        if self._error:
            return []
        with self._lock:
            ids = (ctypes.c_uint32 * 16)()
            count = ctypes.c_uint32()
            if self._cg.CGGetActiveDisplayList(16, ids, ctypes.byref(count)) != 0:
                return []
            main = self._cg.CGMainDisplayID()
            mons = []
            for i in range(count.value):
                did = ids[i]
                r = self._cg.CGDisplayBounds(did)
                w_pts = r.size.width or 1
                scale = float(self._cg.CGDisplayPixelsWide(did)) / w_pts
                mons.append(Monitor(index=i + 1, x=int(r.origin.x), y=int(r.origin.y), width=int(r.size.width),
                                    height=int(r.size.height), primary=(did == main), scale=scale,
                                    name="Display-%d" % did))
            mons.sort(key=lambda m: (not m.primary, m.x, m.y))
            for i, m in enumerate(mons, 1):
                m.index = i
            return mons
