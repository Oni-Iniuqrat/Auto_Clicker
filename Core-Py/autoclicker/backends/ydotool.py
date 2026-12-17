"""Backend Wayland mediante la herramienta ydotool (opcional).

Wayland no permite a las aplicaciones leer la posición global del cursor
ni las teclas globales; por diseño de seguridad:
  - No se puede verificar la posición (se desactiva la verificación).
  - Los atajos F6/F7/F8 globales no están disponibles: use los botones de
    la ventana o las teclas Q/P de la consola.
Requiere 'ydotool' y el servicio 'ydotoold' en ejecución (acceso a /dev/uinput).
Se invoca con una lista de argumentos fija (sin shell), solo números y
nombres de subcomando.
"""
import shutil
import subprocess
from typing import List, Tuple

from .base import Backend, BackendError, Monitor

# ydotool click: 0x00 izq, 0x01 der, 0x02 central; 0x40 = pulsar, 0x80 = soltar
_CODES = {"Left": 0x00, "Right": 0x01, "Middle": 0x02}


class YdotoolBackend(Backend):
    name = "ydotool"
    can_read_position = False
    can_poll_keys = False

    def __init__(self, screen_size: Tuple[int, int] = (0, 0)):
        self._exe = shutil.which("ydotool")
        self._size = screen_size
        self._last = (0, 0)

    def availability(self) -> Tuple[bool, str]:
        if not self._exe:
            return False, "ydotool no está instalado (sudo apt install ydotool)."
        return True, "ydotool (Wayland): sin verificación de posición ni atajos globales"

    def _run(self, *args: str) -> None:
        if not self._exe:
            raise BackendError("ydotool no disponible.")
        try:
            subprocess.run([self._exe] + [str(a) for a in args], check=True, timeout=5,
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        except subprocess.CalledProcessError as exc:
            msg = (exc.stderr or b"").decode("utf-8", "replace").strip()
            raise BackendError("ydotool falló: %s (¿está activo ydotoold?)" % msg) from exc
        except subprocess.TimeoutExpired as exc:
            raise BackendError("ydotool no respondió (¿está activo ydotoold?)") from exc

    def position(self) -> Tuple[int, int]:
        return self._last

    def move(self, x: int, y: int) -> None:
        self._run("mousemove", "--absolute", "-x", int(x), "-y", int(y))
        self._last = (int(x), int(y))

    def press(self, button: str) -> None:
        self._run("click", hex(_CODES.get(button, 0) | 0x40))

    def release(self, button: str) -> None:
        self._run("click", hex(_CODES.get(button, 0) | 0x80))

    def click(self, button: str = "Left", double: bool = False, gap_ms: int = 80) -> int:
        code = hex(_CODES.get(button, 0) | 0xC0)
        if double:
            self._run("click", "--repeat", "2", "--next-delay", max(1, int(gap_ms)), code)
            return 2
        self._run("click", code)
        return 1

    def monitors(self) -> List[Monitor]:
        w, h = self._size
        if w and h:
            return [Monitor(index=1, x=0, y=0, width=w, height=h, primary=True, name="Wayland")]
        return []

    def on_any_monitor(self, x: int, y: int) -> bool:
        mons = self.monitors()
        if not mons:
            return x >= 0 and y >= 0   # tamaño desconocido: solo coordenadas no negativas
        return any(m.contains(x, y) for m in mons)
