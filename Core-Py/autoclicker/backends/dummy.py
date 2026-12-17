"""Backend simulado: no toca el sistema. Para pruebas automáticas y modo sin pantalla."""
import threading
from typing import List, Tuple

from .base import Backend, Monitor


class DummyBackend(Backend):
    name = "dummy"

    def __init__(self, monitors: List[Monitor] = None):
        self._lock = threading.Lock()
        self._pos = (0, 0)
        self._down = set()
        self.keys_down = set()
        self.events = []  # registro (tipo, x, y, botón) para las pruebas
        self._monitors = monitors or [
            Monitor(1, 0, 0, 1920, 1080, True, 1.0, "Principal"),
            Monitor(2, -1280, 0, 1280, 1024, False, 1.0, "Izquierda"),
            Monitor(3, 0, -1080, 1920, 1080, False, 1.5, "Arriba"),
        ]

    def availability(self) -> Tuple[bool, str]:
        return True, "simulado (sin efecto en el sistema)"

    def position(self) -> Tuple[int, int]:
        return self._pos

    def move(self, x: int, y: int) -> None:
        with self._lock:
            self._pos = (int(x), int(y))
            self.events.append(("move", x, y, None))

    def press(self, button: str) -> None:
        with self._lock:
            self._down.add(button)
            self.events.append(("down", self._pos[0], self._pos[1], button))

    def release(self, button: str) -> None:
        with self._lock:
            self._down.discard(button)
            self.events.append(("up", self._pos[0], self._pos[1], button))

    def is_button_down(self, button: str) -> bool:
        return button in self._down

    def is_key_down(self, key: str) -> bool:
        return key in self.keys_down

    def monitors(self) -> List[Monitor]:
        return list(self._monitors)

    def clicks(self) -> int:
        return sum(1 for e in self.events if e[0] == "down")
