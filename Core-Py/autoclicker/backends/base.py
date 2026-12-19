"""Interfaz común de los backends de entrada (mouse/teclado)."""
from dataclasses import dataclass
from typing import List, Optional, Tuple


class BackendError(RuntimeError):
    """Error del backend (no disponible, permiso denegado, etc.)."""


@dataclass
class Monitor:
    index: int
    x: int
    y: int
    width: int
    height: int
    primary: bool = False
    scale: float = 1.0
    name: str = ""

    @property
    def right(self) -> int:  # exclusivo
        return self.x + self.width

    @property
    def bottom(self) -> int:  # exclusivo
        return self.y + self.height

    def contains(self, x: int, y: int) -> bool:
        return self.x <= x < self.right and self.y <= y < self.bottom

    def describe(self) -> str:
        return "#%d %s%s [%d,%d] %dx%d @%d%%" % (
            self.index, self.name, " (principal)" if self.primary else "", self.x, self.y,
            self.width, self.height, round(self.scale * 100))


class Backend:
    """Contrato que implementan x11, macos, ydotool y dummy."""

    name = "base"
    #: el backend puede leer la posición del cursor (permite verificar)
    can_read_position = True
    #: el backend puede leer teclas globales (atajos F6/F7/F8)
    can_poll_keys = True

    def availability(self) -> Tuple[bool, str]:
        return False, "no implementado"

    def position(self) -> Tuple[int, int]:
        raise NotImplementedError

    def move(self, x: int, y: int) -> None:
        raise NotImplementedError

    def press(self, button: str) -> None:
        raise NotImplementedError

    def release(self, button: str) -> None:
        raise NotImplementedError

    def click(self, button: str = "Left", double: bool = False, gap_ms: int = 80) -> int:
        """Clic sencillo o doble en la posición actual. Devuelve clics enviados."""
        import time
        self.press(button)
        self.release(button)
        if not double:
            return 1
        if gap_ms > 0:
            time.sleep(gap_ms / 1000.0)
        self.press(button)
        self.release(button)
        return 2

    def drag(self, button: str, x1: int, y1: int, x2: int, y2: int, ms: int) -> int:
        """Arrastre: pulsa en (x1,y1), se mueve en línea recta hasta (x2,y2) durante ms y suelta.
        El botón se suelta siempre. Devuelve 1 (cuenta como un clic)."""
        import time
        self.move(x1, y1)
        self.press(button)
        try:
            steps = max(2, ms // 10)
            t0 = time.monotonic()
            for i in range(1, steps + 1):
                t = i / steps
                self.move(x1 + round((x2 - x1) * t), y1 + round((y2 - y1) * t))
                rest = ms * t / 1000.0 - (time.monotonic() - t0)
                if rest > 0:
                    time.sleep(rest)
        finally:
            self.release(button)
        return 1

    def release_all(self) -> None:
        for b in ("Left", "Right", "Middle"):
            try:
                if b == "Left" or self.is_button_down(b):
                    self.release(b)
            except Exception:  # noqa: BLE001 - liberar nunca debe fallar
                pass

    def is_key_down(self, key: str) -> bool:
        return False

    def is_button_down(self, button: str) -> bool:
        return False

    def monitors(self) -> List[Monitor]:
        return []

    def virtual_bounds(self) -> Tuple[int, int, int, int]:
        """(left, top, right, bottom) inclusivos del escritorio virtual."""
        mons = self.monitors()
        if not mons:
            return (0, 0, 0, 0)
        return (min(m.x for m in mons), min(m.y for m in mons),
                max(m.right for m in mons) - 1, max(m.bottom for m in mons) - 1)

    def on_any_monitor(self, x: int, y: int) -> bool:
        mons = self.monitors()
        if not mons:
            left, top, right, bottom = self.virtual_bounds()
            return left <= x <= right and top <= y <= bottom and right > left
        return any(m.contains(x, y) for m in mons)

    def monitor_at(self, x: int, y: int) -> Optional[Monitor]:
        for m in self.monitors():
            if m.contains(x, y):
                return m
        return None

    def move_verified(self, x: int, y: int, attempts: int = 3) -> bool:
        import time
        for _ in range(attempts):
            self.move(x, y)
            if not self.can_read_position:
                return True
            px, py = self.position()
            if (px, py) == (x, y):
                return True
            time.sleep(0.003)
        return False

    def describe(self) -> str:
        return self.name

    def close(self) -> None:
        pass
