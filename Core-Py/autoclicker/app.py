"""Contexto de aplicación compartido por la CLI y la GUI."""
import time
from typing import Optional, Tuple

from . import PRODUCT, __version__
from . import backends
from .engine import ClickEngine, EnginePlan, STATE_NAMES
from .storage import APP_DIR, Point, Profile, Store, verify_manifest
from .validation import format_duration, valid_name


class App:
    def __init__(self, data_dir: Optional[str] = None, backend_name: Optional[str] = None, skip_integrity: bool = False):
        self.store = Store(data_dir)
        name = backend_name or self.store.config.get("Backend", "auto")
        self.backend, self.backend_msg = backends.create(name)
        self.store.check_point = self.backend.on_any_monitor
        self.engine = ClickEngine(self.backend)
        self.mode = "CLI"
        self._recorded = True
        self.store.log("Info", "%s v%s iniciado. Backend: %s" % (PRODUCT, __version__, self.backend_msg))
        self.integrity = {"Status": "Omitida", "Failures": [], "Checked": 0}
        if not skip_integrity and self.store.config.get("VerifyIntegrityOnStart", True):
            self.integrity = self.verify_integrity()
            if self.integrity["Status"] == "Mismatch":
                self.store.log("Warn", "Integridad comprometida: " + "; ".join(self.integrity["Failures"]))
        self.profile = self.store.ensure_profiles()

    # -- integridad ---------------------------------------------------------
    @staticmethod
    def verify_integrity() -> dict:
        import os
        for base in (APP_DIR, os.path.dirname(APP_DIR)):
            r = verify_manifest(base)
            if r["Status"] != "NoManifest":
                return r
        return {"Status": "NoManifest", "Failures": [], "Checked": 0}

    # -- perfiles -----------------------------------------------------------
    def select_profile(self, name: str) -> Profile:
        self.profile = self.store.load_profile(name)
        self.store.config["ActiveProfile"] = self.profile.name
        self.store.save_config()
        self.store.log("Info", "Perfil activo: %s" % name)
        return self.profile

    def save_profile(self) -> None:
        self.store.save_profile(self.profile)

    # -- puntos -------------------------------------------------------------
    def add_point(self, x: int, y: int, name: Optional[str] = None, prof: Optional[Profile] = None) -> Point:
        prof = prof or self.profile
        if len(prof.points) >= 500:
            raise ValueError("Máximo de 500 puntos por perfil.")
        name = (name or prof.next_point_name()).strip()
        if not valid_name(name):
            raise ValueError("Nombre de punto inválido: %r" % name)
        if not self.backend.on_any_monitor(x, y):
            raise ValueError("La posición (%d, %d) está fuera de los monitores." % (x, y))
        pt = Point(name=name, x=int(x), y=int(y))
        prof.points.append(pt)
        prof.renumber()
        self.store.save_profile(prof)
        self.store.log("Info", "Punto agregado: %s (%d,%d) al perfil %s" % (name, x, y, prof.name))
        return pt

    def edit_point(self, pid: str, name=None, x=None, y=None, enabled=None, delay_ms=None,
                   action=None, end_x=None, end_y=None, swipe_ms=None) -> Point:
        i = self.profile.find(pid)
        if i < 0:
            raise KeyError("Punto no encontrado.")
        pt = self.profile.points[i]
        nx = pt.x if x is None else int(x)
        ny = pt.y if y is None else int(y)
        if not self.backend.on_any_monitor(nx, ny):
            raise ValueError("La posición (%d, %d) está fuera de los monitores." % (nx, ny))
        if name is not None:
            if not valid_name(name):
                raise ValueError("Nombre inválido: %r" % name)
            pt.name = name.strip()
        pt.x, pt.y = nx, ny
        if enabled is not None:
            pt.enabled = bool(enabled)
        if delay_ms is not None:
            if not -1 <= int(delay_ms) <= 86_400_000:
                raise ValueError("Retardo fuera de rango.")
            pt.delay_ms = int(delay_ms)
        if action is not None:
            if action == "Swipe":
                ex = pt.end_x if end_x is None else int(end_x)
                ey = pt.end_y if end_y is None else int(end_y)
                ms = pt.swipe_ms if swipe_ms is None else int(swipe_ms)
                if not 50 <= ms <= 5000:
                    raise ValueError("Duración del arrastre fuera de rango (50 - 5000 ms).")
                if not self.backend.on_any_monitor(ex, ey):
                    raise ValueError("El fin del arrastre (%d, %d) está fuera de los monitores." % (ex, ey))
                pt.action, pt.end_x, pt.end_y, pt.swipe_ms = "Swipe", ex, ey, ms
            elif action == "Click":
                pt.action = "Click"
            else:
                raise ValueError("Acción inválida: %r" % action)
        self.save_profile()
        return pt

    def add_points(self, points) -> list:
        """Agrega varios puntos ya construidos (por ejemplo, de una macro) con nombres nuevos."""
        prof = self.profile
        if len(prof.points) + len(points) > 500:
            raise ValueError("Máximo de 500 puntos por perfil.")
        for pt in points:
            pt.name = prof.next_point_name()
            prof.points.append(pt)
            prof.renumber()
        self.store.save_profile(prof)
        self.store.log("Info", "%d puntos agregados al perfil %s" % (len(points), prof.name))
        return points

    def remove_points(self, ids) -> int:
        """Elimina varios puntos (lista de Id). Devuelve cuántos se eliminaron."""
        ids = set(ids)
        before = len(self.profile.points)
        self.profile.points = [p for p in self.profile.points if p.id not in ids]
        self.profile.renumber()
        self.save_profile()
        n = before - len(self.profile.points)
        self.store.log("Info", "%d puntos eliminados." % n)
        return n

    def remove_point(self, pid: str) -> bool:
        i = self.profile.find(pid)
        if i < 0:
            return False
        name = self.profile.points.pop(i).name
        self.profile.renumber()
        self.save_profile()
        self.store.log("Info", "Punto eliminado: %s" % name)
        return True

    def duplicate_point(self, pid: str) -> Point:
        import uuid
        i = self.profile.find(pid)
        if i < 0:
            raise KeyError("Punto no encontrado.")
        c = self.profile.points[i].clone()
        c.id = str(uuid.uuid4())
        c.name = (self.profile.points[i].name[:52]) + " (copia)"
        self.profile.points.insert(i + 1, c)
        self.profile.renumber()
        self.save_profile()
        return c

    def move_point(self, pid: str, direction: int) -> bool:
        i = self.profile.find(pid)
        j = i + direction
        if i < 0 or not 0 <= j < len(self.profile.points):
            return False
        pts = self.profile.points
        pts[i], pts[j] = pts[j], pts[i]
        self.profile.renumber()
        self.save_profile()
        return True

    def test_point(self, x: int, y: int) -> bool:
        if not self.backend.on_any_monitor(x, y):
            raise ValueError("La posición (%d, %d) está fuera de los monitores." % (x, y))
        return self.backend.move_verified(x, y)

    def monitor_label(self, x: int, y: int) -> str:
        m = self.backend.monitor_at(x, y)
        if m is None:
            return "fuera de monitores"
        return "Monitor %d%s @%d%%" % (m.index, " (principal)" if m.primary else "", round(m.scale * 100))

    def wait_capture(self, timeout: float = 120.0) -> Optional[Tuple[int, int]]:
        """Captura bloqueante: clic izquierdo o F9 (F9 no hace clic). ESC cancela."""
        b = self.backend
        if not b.can_read_position:
            raise RuntimeError("Este backend no puede leer la posición del cursor (Wayland).")
        t0 = time.monotonic()
        while (b.is_button_down("Left") or b.is_key_down("F9") or b.is_key_down("Escape")) and time.monotonic() - t0 < 5:
            time.sleep(0.02)
        while time.monotonic() - t0 < timeout:
            if b.is_key_down("Escape"):
                return None
            if b.is_button_down("Left") or b.is_key_down("F9"):
                pos = b.position()
                t1 = time.monotonic()
                while (b.is_button_down("Left") or b.is_key_down("F9")) and time.monotonic() - t1 < 5:
                    time.sleep(0.015)
                return pos if b.on_any_monitor(*pos) else None
            time.sleep(0.015)
        return None

    def wait_macro(self, timeout: float = 600.0) -> list:
        """Grabación bloqueante de una macro (CLI). Devuelve los puntos (sin guardar)."""
        rec = MacroRecorder(self.backend, timeout=timeout)
        while not rec.step():
            time.sleep(0.01)
        return macro_to_points(rec.events)

    # -- ejecución ----------------------------------------------------------
    def make_plan(self, prof: Optional[Profile] = None, **kw) -> EnginePlan:
        return EnginePlan.from_profile(prof or self.profile, self.store.config, **kw)

    def start(self, plan: EnginePlan, mode: str = "CLI") -> None:
        self.engine.start(plan)
        self.mode = mode
        self._recorded = False
        self.store.log("Info", "Automatización iniciada (%s). Perfil: %s. Intervalo: %d ms." % (mode, plan.profile_name, plan.interval_ms))

    def pump_events(self) -> None:
        for e in self.engine.drain_events():
            parts = e.split("|", 2)
            if len(parts) == 3:
                lvl = {"ERROR": "Error", "WARN": "Warn", "DEBUG": "Debug"}.get(parts[1], "Info")
                self.store.log(lvl, "[motor %s] %s" % (parts[0], parts[2]))
            else:
                self.store.log("Info", e)

    def complete_session(self) -> Optional[dict]:
        if self._recorded or self.engine.busy or self.engine.plan is None:
            return None
        self._recorded = True
        self.pump_events()
        rec = self.engine.session_record(self.mode)
        try:
            self.store.add_session(rec)
        except OSError as exc:
            self.store.log("Error", "No se pudo guardar la estadística: %s" % exc)
        return rec

    def snapshot(self) -> dict:
        e = self.engine
        rem = e.session_remaining()
        return {
            "State": e.state, "StateText": STATE_NAMES.get(e.state, e.state), "Busy": e.busy, "Paused": e.paused,
            "Cycles": e.cycles, "Clicks": e.clicks, "Skipped": e.skipped, "CurrentPoint": e.current_point,
            "Phase": e.phase, "RemainingMs": e.remaining_ms, "PhaseTotalMs": e.phase_total_ms,
            "ActiveSeconds": e.active_seconds, "WallSeconds": e.wall_seconds,
            "Elapsed": format_duration(e.active_seconds),
            "Remaining": "Sin límite" if rem < 0 else format_duration(rem + 0.999),
            "EndReason": e.end_reason, "LastError": e.last_error,
        }

    def shutdown(self) -> None:
        if self.engine.busy:
            self.engine.stop("Aplicación cerrada")
            self.engine.join(2)
            self.complete_session()
        try:
            self.backend.release_all()
        except Exception:  # noqa: BLE001
            pass
        self.backend.close()


def _clamp(v: int, lo: int, hi: int) -> int:
    return max(lo, min(hi, v))


def macro_to_points(events) -> list:
    """Convierte acciones grabadas (x1, y1, t1, x2, y2, t2; t en segundos) en puntos.

    Un movimiento de más de 10 px entre pulsar y soltar es un arrastre (su duración se conserva, 50-5000 ms);
    si no, es un clic. El tiempo entre una acción y la siguiente se guarda como retardo propio del punto
    (el motor espera ese tiempo después de la acción). El último punto usa el intervalo del perfil.
    """
    pts = []
    for i, (x1, y1, t1, x2, y2, t2) in enumerate(events):
        p = Point(name="Macro %d" % (i + 1), x=int(x1), y=int(y1))
        if abs(x2 - x1) > 10 or abs(y2 - y1) > 10:
            p.action, p.end_x, p.end_y = "Swipe", int(x2), int(y2)
            p.swipe_ms = _clamp(int(round((t2 - t1) * 1000)), 50, 5000)
        if i + 1 < len(events):
            p.delay_ms = _clamp(int(round((events[i + 1][2] - t2) * 1000)), 0, 86_400_000)
        pts.append(p)
    return pts


class MacroRecorder:
    """Graba acciones del ratón en secuencia: clic izquierdo, arrastre y F9 (posición sin clic),
    con el tiempo entre ellas. ESC termina. step() se llama cada ~10-20 ms; devuelve True al terminar.
    max_actions > 0 termina al llegar a ese número de acciones."""

    def __init__(self, backend, max_actions: int = 0, timeout: float = 600.0):
        if not backend.can_read_position:
            raise RuntimeError("Este backend no puede leer la posición del cursor (Wayland).")
        self.b, self.max_actions, self.timeout = backend, max_actions, timeout
        self.events = []
        self.t0 = time.monotonic()
        self.armed = False
        self.down = None
        self.f9 = False
        self.done = False

    def step(self) -> bool:
        b, now = self.b, time.monotonic()
        left, f9, esc = b.is_button_down("Left"), b.is_key_down("F9"), b.is_key_down("Escape")
        if not self.armed:                              # espera a que se suelte todo (el clic que abrió la captura)
            self.armed = not (left or f9 or esc) and now - self.t0 > 0.3
            return False
        if esc or now - self.t0 > self.timeout:
            self.done = True
            return True
        if self.down is None and left:
            self.down = (b.position(), now)
        elif self.down is not None and not left:
            (x1, y1), t1 = self.down
            x2, y2 = b.position()
            self.events.append((x1, y1, t1, x2, y2, now))
            self.down = None
        if f9 and not self.f9 and self.down is None:
            x, y = b.position()
            self.events.append((x, y, now, x, y, now))
        self.f9 = f9
        if self.max_actions and len(self.events) >= self.max_actions:
            self.done = True
        return self.done

