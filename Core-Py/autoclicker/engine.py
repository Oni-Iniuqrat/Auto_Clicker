"""Motor de automatización en hilo independiente (equivalente a ACv3.ClickEngine).

Precisión temporal: se usa time.perf_counter() (reloj monotónico de alta
resolución) como referencia; nunca la suma de sleep(). Solo se acumula el
tiempo no pausado. El intervalo empieza al terminar el clic (modo
'AfterClick') o se programa sobre una cadencia fija sin deriva ('FixedRate').
"""
import threading
import time
from collections import deque
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import List, Optional

from .backends.base import Backend
from .storage import Point, Profile

STATE_NAMES = {
    "Idle": "Inactivo", "Waiting": "Espera inicial", "Running": "En ejecución", "Paused": "Pausado",
    "Stopping": "Deteniendo", "Finished": "Finalizado", "Error": "Error",
}


@dataclass
class EnginePlan:
    points: List[Point] = field(default_factory=list)
    interval_ms: int = 1000
    initial_delay_ms: int = 0
    button: str = "Left"
    double_click: bool = False
    double_click_gap_ms: int = 80
    max_cycles: int = 0
    max_clicks: int = 0
    max_duration_sec: float = 0
    cycle_pause_ms: int = 0
    fixed_rate: bool = False
    stop_key: str = "F6"
    pause_key: str = "F7"
    emergency_key: str = "F8"
    poll_hotkeys: bool = True
    safety_max_cycles: int = 1_000_000
    verify_position: bool = True
    dry_run: bool = False
    profile_name: str = ""

    @staticmethod
    def from_profile(p: Profile, config: dict, cycles=None, clicks=None, duration=None, interval_ms=None,
                     immediate: bool = False, dry_run: bool = False) -> "EnginePlan":
        hk = config.get("Hotkeys", {})
        return EnginePlan(
            points=[pt.clone() for pt in p.points],
            interval_ms=int(interval_ms if interval_ms is not None else p.interval_ms),
            initial_delay_ms=0 if (immediate or p.start_mode == "Immediate") else p.initial_delay_ms,
            button=p.button, double_click=p.double_click, double_click_gap_ms=p.double_click_gap_ms,
            max_cycles=int(cycles if cycles is not None else p.max_cycles),
            max_clicks=int(clicks if clicks is not None else p.max_clicks),
            max_duration_sec=float(duration if duration is not None else p.max_duration_sec),
            cycle_pause_ms=p.cycle_pause_ms, fixed_rate=(p.timing_mode == "FixedRate"),
            stop_key=hk.get("Stop", "F6"), pause_key=hk.get("Pause", "F7"), emergency_key=hk.get("Emergency", "F8"),
            safety_max_cycles=int(config.get("SafetyMaxCycles", 1_000_000)),
            verify_position=bool(config.get("VerifyPosition", True)), dry_run=dry_run, profile_name=p.name)

    def is_infinite(self) -> bool:
        return self.max_cycles <= 0 and self.max_clicks <= 0 and self.max_duration_sec <= 0


class _Clock:
    """Cronómetro pausable (equivalente a Stopwatch)."""

    def __init__(self):
        self._acc = 0.0
        self._start = None

    def start(self):
        if self._start is None:
            self._start = time.perf_counter()

    def stop(self):
        if self._start is not None:
            self._acc += time.perf_counter() - self._start
            self._start = None

    @property
    def running(self) -> bool:
        return self._start is not None

    @property
    def elapsed(self) -> float:
        return self._acc + ((time.perf_counter() - self._start) if self._start is not None else 0.0)


class ClickEngine:
    def __init__(self, backend: Backend):
        self.backend = backend
        self._lock = threading.Lock()
        self._events = deque(maxlen=5000)
        self._thread: Optional[threading.Thread] = None
        self.plan: Optional[EnginePlan] = None
        self._points: List[Point] = []
        self._reset()

    def _reset(self):
        self._stop = False
        self._paused = False
        self.emergency = False
        self.state = "Idle"
        self.cycles = 0
        self.clicks = 0
        self.skipped = 0
        self.current_point = ""
        self.current_index = -1
        self.phase = ""
        self.end_reason = ""
        self.last_error = ""
        self.remaining_ms = 0.0
        self.phase_total_ms = 0.0
        self._active = _Clock()
        self._wall = _Clock()
        self.started_utc = None
        self._last_keys = (False, False, False)

    # -- estado -------------------------------------------------------------
    @property
    def busy(self) -> bool:
        return self.state in ("Waiting", "Running", "Paused", "Stopping")

    @property
    def paused(self) -> bool:
        return self._paused

    @property
    def active_seconds(self) -> float:
        return self._active.elapsed

    @property
    def wall_seconds(self) -> float:
        return self._wall.elapsed

    def session_remaining(self) -> float:
        p = self.plan
        if p is None:
            return -1
        best = -1.0
        if p.max_duration_sec > 0:
            best = max(0.0, p.max_duration_sec - self._active.elapsed)
        if p.max_cycles > 0 and self._points:
            per_cycle = sum(pt.delay_ms if pt.delay_ms >= 0 else p.interval_ms for pt in self._points) + p.cycle_pause_ms
            est = max(0.0, (p.max_cycles - self.cycles) * per_cycle / 1000.0)
            best = est if best < 0 else min(best, est)
        return best

    def drain_events(self) -> List[str]:
        with self._lock:
            out = list(self._events)
            self._events.clear()
            return out

    def _log(self, level: str, msg: str):
        with self._lock:
            self._events.append("%s|%s|%s" % (datetime.now().strftime("%H:%M:%S.%f")[:-3], level, msg))

    # -- validación ---------------------------------------------------------
    def validate(self, plan: EnginePlan) -> List[str]:
        e = []
        if not 10 <= plan.interval_ms <= 86_400_000:
            e.append("Intervalo fuera de rango (10 ms - 24 h).")
        if not 0 <= plan.initial_delay_ms <= 3_600_000:
            e.append("Espera inicial fuera de rango (0 - 3600 s).")
        if plan.button not in ("Left", "Right", "Middle"):
            e.append("Botón no válido.")
        if not 0 <= plan.double_click_gap_ms <= 2000:
            e.append("Separación de doble clic fuera de rango.")
        if plan.max_cycles < 0 or plan.max_clicks < 0 or plan.max_duration_sec < 0 or plan.cycle_pause_ms < 0:
            e.append("Límites negativos no permitidos.")
        if plan.safety_max_cycles <= 0:
            e.append("El tope de seguridad de ciclos debe ser mayor que 0.")
        active = [p for p in plan.points if p.enabled]
        if not active:
            e.append("No hay puntos activos.")
        for p in active:
            if not self.backend.on_any_monitor(p.x, p.y):
                e.append("El punto '%s' (%d,%d) está fuera de los monitores." % (p.name, p.x, p.y))
            if p.is_swipe:
                if not self.backend.on_any_monitor(p.end_x, p.end_y):
                    e.append("El fin del arrastre de '%s' (%d,%d) está fuera de los monitores." % (p.name, p.end_x, p.end_y))
                if not 50 <= p.swipe_ms <= 5000:
                    e.append("Duración de arrastre inválida en '%s' (50 - 5000 ms)." % p.name)
        return e

    # -- control ------------------------------------------------------------
    def start(self, plan: EnginePlan) -> None:
        with self._lock:
            if self.busy:
                raise RuntimeError("El motor ya está en ejecución.")
        errors = self.validate(plan)
        if errors:
            raise ValueError(" ".join(errors))
        self._reset()
        self.plan = plan
        self._points = sorted((p.clone() for p in plan.points if p.enabled), key=lambda p: p.order)
        if not self.backend.can_read_position:
            plan.verify_position = False
        self._last_keys = self._read_keys()
        self.started_utc = datetime.now(timezone.utc)
        self._wall.start()
        self.state = "Waiting"
        self._thread = threading.Thread(target=self._run, name="ACv3.ClickEngine", daemon=True)
        self._thread.start()

    def stop(self, reason: str = "Detenido por el usuario") -> None:
        if not self.busy:
            return
        if not self.end_reason:
            self.end_reason = reason
        self._stop = True
        self._paused = False

    def emergency_stop(self) -> None:
        self.emergency = True
        self.end_reason = "Parada de emergencia"
        self._stop = True
        self._paused = False
        try:
            self.backend.release_all()
        except Exception:  # noqa: BLE001
            pass

    def toggle_pause(self) -> None:
        if not self.busy:
            return
        self._paused = not self._paused
        self._log("INFO", "Pausado" if self._paused else "Reanudado")

    def set_paused(self, paused: bool) -> None:
        if self.busy and self._paused != paused:
            self.toggle_pause()

    def join(self, timeout: float = None) -> bool:
        t = self._thread
        if t is None:
            return True
        t.join(timeout)
        return not t.is_alive()

    # -- hilo ---------------------------------------------------------------
    def _read_keys(self):
        p = self.plan
        if p is None or not p.poll_hotkeys or not self.backend.can_poll_keys:
            return (False, False, False)
        try:
            return (self.backend.is_key_down(p.stop_key), self.backend.is_key_down(p.pause_key),
                    self.backend.is_key_down(p.emergency_key))
        except Exception:  # noqa: BLE001
            return (False, False, False)

    def _poll_hotkeys(self):
        s, pz, e = self._read_keys()
        ls, lp, le = self._last_keys
        if e and not le:
            self._log("WARN", "Tecla de emergencia")
            self.emergency_stop()
        elif s and not ls:
            self._log("INFO", "Tecla de detención")
            self.stop("Detenido con tecla de acceso rápido")
        elif pz and not lp:
            self.toggle_pause()
        self._last_keys = (s, pz, e)

    def _duration_reached(self) -> bool:
        return self.plan.max_duration_sec > 0 and self._active.elapsed >= self.plan.max_duration_sec

    def _wait(self, ms: float, phase: str, counts_active: bool) -> str:
        """Devuelve 'done', 'stopped' o 'limit'."""
        self.phase = phase
        self.phase_total_ms = ms
        last = time.perf_counter()
        waited = 0.0
        while True:
            self._poll_hotkeys()
            if self._stop:
                return "stopped"
            now = time.perf_counter()
            delta = (now - last) * 1000.0
            last = now
            if self._paused:
                self._active.stop()
                self.state = "Paused"
            else:
                waited += delta
                if counts_active:
                    self._active.start()
                self.state = "Running" if counts_active else "Waiting"
            rem = ms - waited
            self.remaining_ms = max(0.0, rem)
            if counts_active and self._duration_reached():
                if not self.end_reason:
                    self.end_reason = "Duración máxima alcanzada"
                return "limit"
            if rem <= 0:
                return "done"
            if self._paused or rem > 25:
                time.sleep(0.010)
            elif rem > 3:
                time.sleep(0.001)
            else:
                time.sleep(0)

    def _limits_reached(self) -> bool:
        p = self.plan
        if self._stop:
            return True
        if p.max_cycles > 0 and self.cycles >= p.max_cycles:
            self.end_reason = "Ciclos completados"
            return True
        if p.max_clicks > 0 and self.clicks >= p.max_clicks:
            self.end_reason = "Cantidad de clics alcanzada"
            return True
        if self._duration_reached():
            self.end_reason = "Duración máxima alcanzada"
            return True
        if self.cycles >= p.safety_max_cycles:
            self.end_reason = "Límite de seguridad de ciclos alcanzado"
            return True
        return False

    def _run(self):
        p = self.plan
        failures = 0
        try:
            self._log("INFO", "Inicio de sesión. Perfil: %s. Puntos activos: %d. Intervalo: %d ms. Modo: %s%s" % (
                p.profile_name, len(self._points), p.interval_ms,
                "cadencia fija" if p.fixed_rate else "intervalo tras clic",
                " (SIMULACIÓN, sin clics)" if p.dry_run else ""))
            if p.initial_delay_ms > 0 and self._wait(p.initial_delay_ms, "Espera inicial", False) != "done":
                return
            self.state = "Running"
            self._active.start()
            next_at = None
            idx = 0
            while not self._limits_reached():
                pt = self._points[idx]
                self.current_index, self.current_point, self.phase = idx, pt.name, "Clic"
                if not self.backend.on_any_monitor(pt.x, pt.y) or (pt.is_swipe and not self.backend.on_any_monitor(pt.end_x, pt.end_y)):
                    self._log("ERROR", "Punto fuera de los monitores: %s (%d,%d)" % (pt.name, pt.x, pt.y))
                    self.end_reason = "Punto fuera de los monitores"
                    break
                if p.verify_position:
                    ok = self.backend.move_verified(pt.x, pt.y)
                else:
                    self.backend.move(pt.x, pt.y)
                    ok = True
                if not ok:
                    self.skipped += 1
                    failures += 1
                    self._log("WARN", "No se pudo verificar la posición de '%s'. Clic omitido." % pt.name)
                    if failures >= 3:
                        self.end_reason = "Posición no verificable (3 intentos)"
                        break
                else:
                    failures = 0
                    if p.dry_run:
                        self.clicks += 1 if pt.is_swipe else (2 if p.double_click else 1)
                    elif not self._stop:
                        if pt.is_swipe:
                            self.clicks += self.backend.drag(p.button, pt.x, pt.y, pt.end_x, pt.end_y, pt.swipe_ms)
                        else:
                            self.clicks += self.backend.click(p.button, p.double_click, p.double_click_gap_ms)
                idx += 1
                if idx >= len(self._points):
                    idx = 0
                    self.cycles += 1
                if self._limits_reached():
                    break
                wait_ms = float(pt.delay_ms if pt.delay_ms >= 0 else p.interval_ms)
                if idx == 0 and p.cycle_pause_ms > 0:
                    wait_ms += p.cycle_pause_ms
                if p.fixed_rate:
                    now_active = self._active.elapsed * 1000.0
                    if next_at is None:
                        next_at = now_active
                    next_at += wait_ms
                    target = next_at - now_active
                    if target < 0:
                        if -target > wait_ms:
                            next_at = now_active
                        target = 0.0
                    wait_ms = target
                if wait_ms > 0:
                    if self._wait(wait_ms, "Intervalo", True) != "done":
                        break
                else:
                    self._poll_hotkeys()
        except Exception as exc:  # noqa: BLE001
            self.last_error = str(exc)
            self.end_reason = "Error: %s" % exc
            self._log("ERROR", str(exc))
            self.state = "Error"
        finally:
            try:
                self.backend.release(p.button)
                self.backend.release_all()
            except Exception:  # noqa: BLE001
                pass
            self._active.stop()
            self._wall.stop()
            self.remaining_ms = 0.0
            self.phase = ""
            if not self.end_reason:
                self.end_reason = "Detenido por el usuario" if self._stop else "Finalizado"
            self._log("INFO", "Fin de sesión: %s. Ciclos: %d. Clics: %d. Omitidos: %d. Tiempo activo: %.1f s" % (
                self.end_reason, self.cycles, self.clicks, self.skipped, self._active.elapsed))
            if self.state != "Error":
                self.state = "Finished"

    # -- registro de sesión -------------------------------------------------
    def session_record(self, mode: str) -> dict:
        p = self.plan
        return {
            "StartLocal": self.started_utc.astimezone().strftime("%Y-%m-%d %H:%M:%S") if self.started_utc else "",
            "EndLocal": datetime.now().strftime("%Y-%m-%d %H:%M:%S"), "Profile": p.profile_name if p else "",
            "Mode": mode, "Points": len(self._points), "IntervalMs": p.interval_ms if p else 0,
            "Cycles": self.cycles, "Clicks": self.clicks, "Skipped": self.skipped,
            "ActiveSeconds": round(self.active_seconds, 3), "WallSeconds": round(self.wall_seconds, 3),
            "DryRun": bool(p and p.dry_run), "EndReason": self.end_reason,
        }
