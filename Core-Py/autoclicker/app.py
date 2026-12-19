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
