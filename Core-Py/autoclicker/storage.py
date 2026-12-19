"""Rutas, configuración, perfiles, registro y estadísticas.

Capa 4 (aislamiento): todos los datos viven en UNA carpeta propia
(portable junto a la app, o del usuario si la app está instalada en una
ruta de solo lectura). Directorios 0700 y archivos 0600 en POSIX.
"""
import copy
import csv
import datetime as _dt
import hashlib
import json
import os
import stat
import sys
import threading
import unicodedata
import uuid
from dataclasses import dataclass, field
from typing import Callable, List, Optional

from . import PRODUCT, __version__
from .validation import validate_config_dict, validate_profile_dict, valid_name

APP_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))   # carpeta que contiene 'autoclicker'


# ----------------------------------------------------------------------------
# RUTAS
# ----------------------------------------------------------------------------

def _user_data_dir() -> str:
    if sys.platform == "darwin":
        return os.path.join(os.path.expanduser("~"), "Library", "Application Support", "AutoClicker Secure")
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "autoclicker-secure")


def resolve_data_dir() -> str:
    """AUTOCLICKER_HOME > modo portable (portable.flag) > carpeta del usuario."""
    env = os.environ.get("AUTOCLICKER_HOME")
    if env:
        return os.path.abspath(env)
    for base in (APP_DIR, os.path.dirname(APP_DIR)):
        if os.path.isfile(os.path.join(base, "portable.flag")):
            return os.path.join(base, "data")
    return _user_data_dir()


def secure_makedirs(path: str) -> None:
    os.makedirs(path, exist_ok=True)
    if os.name == "posix":
        try:
            os.chmod(path, stat.S_IRWXU)
        except OSError:
            pass


def atomic_write(path: str, text: str) -> None:
    """Escritura atómica con permisos 0600."""
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


# ----------------------------------------------------------------------------
# MODELO
# ----------------------------------------------------------------------------

def _now() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


@dataclass
class Point:
    name: str
    x: int
    y: int
    enabled: bool = True
    order: int = 0
    delay_ms: int = -1
    id: str = field(default_factory=lambda: str(uuid.uuid4()))
    action: str = "Click"   # "Click" o "Swipe" (arrastre: pulsar en x,y, mover a end_x,end_y y soltar)
    end_x: int = 0
    end_y: int = 0
    swipe_ms: int = 300

    @property
    def is_swipe(self) -> bool:
        return self.action == "Swipe"

    def action_text(self) -> str:
        return "Arrastre a (%d,%d) %d ms" % (self.end_x, self.end_y, self.swipe_ms) if self.is_swipe else "Clic"

    def to_dict(self) -> dict:
        d = {"Id": self.id, "Name": self.name, "X": self.x, "Y": self.y, "Enabled": self.enabled,
             "Order": self.order, "DelayMs": self.delay_ms, "Action": self.action}
        if self.is_swipe:
            d.update({"EndX": self.end_x, "EndY": self.end_y, "SwipeMs": self.swipe_ms})
        return d

    @staticmethod
    def from_dict(d: dict) -> "Point":
        return Point(name=str(d["Name"]), x=int(d["X"]), y=int(d["Y"]), enabled=bool(d.get("Enabled", True)),
                     order=int(d.get("Order", 0)), delay_ms=int(d.get("DelayMs", -1)),
                     id=str(d.get("Id") or uuid.uuid4()),
                     action="Swipe" if d.get("Action") == "Swipe" else "Click",
                     end_x=int(d.get("EndX", d["X"])), end_y=int(d.get("EndY", d["Y"])),
                     swipe_ms=int(d.get("SwipeMs", 300)))

    def clone(self) -> "Point":
        return copy.copy(self)


@dataclass
class Profile:
    name: str
    interval_ms: int = 2000
    initial_delay_ms: int = 5000
    start_mode: str = "Delayed"
    button: str = "Left"
    double_click: bool = False
    double_click_gap_ms: int = 80
    max_cycles: int = 0
    max_clicks: int = 0
    max_duration_sec: int = 0
    cycle_pause_ms: int = 0
    timing_mode: str = "AfterClick"
    description: str = ""
    points: List[Point] = field(default_factory=list)
    id: str = field(default_factory=lambda: str(uuid.uuid4()))
    created_utc: str = field(default_factory=_now)
    modified_utc: str = field(default_factory=_now)

    def renumber(self) -> None:
        for i, p in enumerate(self.points, 1):
            p.order = i

    def to_dict(self) -> dict:
        self.renumber()
        return {
            "SchemaVersion": 3, "Id": self.id, "Name": self.name, "Description": self.description,
            "IntervalMs": self.interval_ms, "InitialDelayMs": self.initial_delay_ms, "StartMode": self.start_mode,
            "Button": self.button, "DoubleClick": self.double_click, "DoubleClickGapMs": self.double_click_gap_ms,
            "MaxCycles": self.max_cycles, "MaxClicks": self.max_clicks, "MaxDurationSec": self.max_duration_sec,
            "CyclePauseMs": self.cycle_pause_ms, "TimingMode": self.timing_mode,
            "Points": [p.to_dict() for p in self.points],
            "CreatedUtc": self.created_utc, "ModifiedUtc": self.modified_utc,
            "Generator": "%s %s (%s)" % (PRODUCT, __version__, sys.platform),
        }

    @staticmethod
    def from_dict(d: dict, check_point: Optional[Callable[[int, int], bool]] = None) -> "Profile":
        errors = validate_profile_dict(d, check_point)
        if errors:
            raise ValueError("Perfil inválido: " + " ".join(errors))
        pts = sorted((Point.from_dict(p) for p in (d.get("Points") or [])), key=lambda p: p.order)
        prof = Profile(
            name=d["Name"].strip(), interval_ms=int(d["IntervalMs"]), initial_delay_ms=int(d.get("InitialDelayMs", 0)),
            start_mode=d.get("StartMode", "Delayed"), button=d.get("Button", "Left"),
            double_click=bool(d.get("DoubleClick", False)), double_click_gap_ms=int(d.get("DoubleClickGapMs", 80)),
            max_cycles=int(d.get("MaxCycles", 0)), max_clicks=int(d.get("MaxClicks", 0)),
            max_duration_sec=int(d.get("MaxDurationSec", 0)), cycle_pause_ms=int(d.get("CyclePauseMs", 0)),
            timing_mode=d.get("TimingMode", "AfterClick"), description=str(d.get("Description", "") or ""),
            points=pts, id=str(d.get("Id") or uuid.uuid4()), created_utc=str(d.get("CreatedUtc") or _now()),
            modified_utc=str(d.get("ModifiedUtc") or _now()))
        prof.renumber()
        return prof

    def next_point_name(self) -> str:
        names = {p.name for p in self.points}
        n = len(self.points) + 1
        while "Punto %d" % n in names:
            n += 1
        return "Punto %d" % n

    def find(self, pid: str) -> int:
        for i, p in enumerate(self.points):
            if p.id == pid:
                return i
        return -1


def default_config() -> dict:
    return {
        "SchemaVersion": 3,
        "Theme": "Dark",
        "Hotkeys": {"Stop": "F6", "Pause": "F7", "Emergency": "F8"},
        "Defaults": {"IntervalMs": 2000, "InitialDelayMs": 5000, "Button": "Left", "DoubleClick": False,
                     "DoubleClickGapMs": 80},
        "SafetyMaxCycles": 1_000_000,
        "ConfirmInfinite": True,
        "VerifyPosition": True,
        "ProfilesDir": "Profiles",
        "LogsDir": "Logs",
        "ActiveProfile": "Pruebas",
        "AutoSave": True,
        "VerifyIntegrityOnStart": True,
        "LogLevel": "Info",
        "Backend": "auto",
    }


def file_slug(name: str) -> str:
    norm = unicodedata.normalize("NFD", name)
    out = []
    for c in norm:
        if unicodedata.category(c) == "Mn":
            continue
        if c.isalnum() or c in "-_":
            out.append(c.lower())
        elif c in " .":
            out.append("-")
    slug = "".join(out).strip("-")
    return (slug or "perfil") + ".json"


# ----------------------------------------------------------------------------
# ALMACÉN
# ----------------------------------------------------------------------------

_LEVELS = {"Debug": 0, "Info": 1, "Warn": 2, "Error": 3}


class Store:
    """Configuración + perfiles + registro + estadísticas en una carpeta aislada."""

    def __init__(self, data_dir: Optional[str] = None):
        self.data_dir = os.path.abspath(data_dir or resolve_data_dir())
        secure_makedirs(self.data_dir)
        self.config_file = os.path.join(self.data_dir, "config.json")
        self._log_lock = threading.Lock()
        self.log_buffer = []  # type: List[str]
        self.config = self._load_config()
        self.profiles_dir = ""
        self.logs_dir = ""
        self.apply_dirs()
        self.check_point = None  # type: Optional[Callable[[int, int], bool]]

    # -- rutas --------------------------------------------------------------
    def _resolve(self, p: str) -> str:
        p = os.path.expanduser(p)
        return p if os.path.isabs(p) else os.path.normpath(os.path.join(self.data_dir, p))

    def apply_dirs(self) -> None:
        self.profiles_dir = self._resolve(self.config["ProfilesDir"])
        self.logs_dir = self._resolve(self.config["LogsDir"])
        secure_makedirs(self.profiles_dir)
        secure_makedirs(self.logs_dir)

    # -- registro (sin datos privados) ---------------------------------------
    def log(self, level: str, message: str) -> None:
        if _LEVELS.get(level, 1) < _LEVELS.get(self.config.get("LogLevel", "Info"), 1):
            return
        ts = _dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S.%f")[:-3]
        line = "%s [%s] %s" % (ts, level.upper(), " ".join(str(message).splitlines()))
        with self._log_lock:
            self.log_buffer.append(line)
            del self.log_buffer[:-2000]
            if self.logs_dir:
                try:
                    path = os.path.join(self.logs_dir, "autoclicker-%s.log" % _dt.date.today().strftime("%Y%m%d"))
                    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
                    with os.fdopen(fd, "a", encoding="utf-8") as f:
                        f.write(line + "\n")
                except OSError:
                    pass

    # -- configuración ------------------------------------------------------
    def _load_config(self) -> dict:
        cfg = default_config()
        if not os.path.exists(self.config_file):
            atomic_write(self.config_file, json.dumps(cfg, indent=2, ensure_ascii=False))
            return cfg
        try:
            with open(self.config_file, "r", encoding="utf-8-sig") as f:
                saved = json.load(f)
            if not isinstance(saved, dict):
                raise ValueError("no es un objeto")
            for k, v in saved.items():
                if k in cfg and isinstance(cfg[k], dict) and isinstance(v, dict):
                    cfg[k].update({kk: vv for kk, vv in v.items() if kk in cfg[k]})
                elif k in cfg:
                    cfg[k] = v
            bad = validate_config_dict(cfg)
            if bad:
                cfg = self._repair(cfg, bad)
        except (OSError, ValueError) as exc:
            backup = self.config_file + ".corrupto-" + _dt.datetime.now().strftime("%Y%m%d%H%M%S")
            try:
                os.replace(self.config_file, backup)
            except OSError:
                pass
            cfg = default_config()
            self.log_buffer.append("config.json inválido (%s); copia en %s" % (exc, backup))
        atomic_write(self.config_file, json.dumps(cfg, indent=2, ensure_ascii=False))
        return cfg

    @staticmethod
    def _repair(cfg: dict, bad: List[str]) -> dict:
        d = default_config()
        for item in bad:
            parts = item.split(".")
            if len(parts) == 2:
                cfg[parts[0]][parts[1]] = d[parts[0]][parts[1]]
            else:
                cfg[parts[0]] = d[parts[0]]
        return cfg

    def save_config(self) -> None:
        bad = validate_config_dict(self.config)
        if bad:
            raise ValueError("Configuración inválida: " + ", ".join(bad))
        atomic_write(self.config_file, json.dumps(self.config, indent=2, ensure_ascii=False))

    def reset_config(self) -> None:
        self.config = default_config()
        self.save_config()
        self.apply_dirs()
        self.log("Info", "Configuración restaurada a valores predeterminados.")

    # -- perfiles -----------------------------------------------------------
    def new_profile_object(self, name: str) -> Profile:
        if not valid_name(name):
            raise ValueError("Nombre de perfil inválido: %r" % name)
        d = self.config["Defaults"]
        return Profile(name=name.strip(), interval_ms=d["IntervalMs"], initial_delay_ms=d["InitialDelayMs"],
                       button=d["Button"], double_click=d["DoubleClick"], double_click_gap_ms=d["DoubleClickGapMs"])

    def profile_path(self, name: str) -> str:
        return os.path.join(self.profiles_dir, file_slug(name))

    def list_profiles(self) -> List[dict]:
        out = []
        try:
            files = sorted(f for f in os.listdir(self.profiles_dir) if f.lower().endswith(".json"))
        except OSError:
            files = []
        for f in files:
            path = os.path.join(self.profiles_dir, f)
            try:
                with open(path, "r", encoding="utf-8-sig") as fh:
                    d = json.load(fh)
                out.append({"Name": str(d.get("Name", f)), "File": f, "Points": len(d.get("Points") or []),
                            "Valid": not validate_profile_dict(d)})
            except (OSError, ValueError):
                out.append({"Name": f[:-5], "File": f, "Points": 0, "Valid": False})
        return sorted(out, key=lambda x: x["Name"].lower())

    def exists(self, name: str) -> bool:
        return os.path.exists(self.profile_path(name)) or any(
            p["Name"].lower() == name.lower() for p in self.list_profiles())

    def _path_for_existing(self, name: str) -> str:
        path = self.profile_path(name)
        if os.path.exists(path):
            return path
        for p in self.list_profiles():
            if p["Name"].lower() == name.lower():
                return os.path.join(self.profiles_dir, p["File"])
        raise KeyError("Perfil no encontrado: %s" % name)

    def load_profile(self, name: str) -> Profile:
        with open(self._path_for_existing(name), "r", encoding="utf-8-sig") as f:
            return Profile.from_dict(json.load(f))

    def save_profile(self, prof: Profile) -> None:
        prof.modified_utc = _now()
        data = prof.to_dict()
        errors = validate_profile_dict(data)
        if errors:
            raise ValueError("No se guarda un perfil inválido: " + " ".join(errors))
        atomic_write(self.profile_path(prof.name), json.dumps(data, indent=2, ensure_ascii=False))

    def create_profile(self, name: str) -> Profile:
        if self.exists(name):
            raise ValueError("Ya existe un perfil llamado %r." % name)
        p = self.new_profile_object(name)
        self.save_profile(p)
        self.log("Info", "Perfil creado: %s" % name)
        return p

    def unique_name(self, base: str) -> str:
        base = base[:54]
        cand, i = base, 2
        while self.exists(cand):
            cand = "%s %d" % (base, i)
            i += 1
        return cand

    def rename_profile(self, name: str, new_name: str) -> Profile:
        if not valid_name(new_name):
            raise ValueError("Nombre inválido: %r" % new_name)
        if name.lower() != new_name.lower() and self.exists(new_name):
            raise ValueError("Ya existe un perfil llamado %r." % new_name)
        old_path = self._path_for_existing(name)
        p = self.load_profile(name)
        p.name = new_name.strip()
        self.save_profile(p)
        if os.path.abspath(old_path) != os.path.abspath(self.profile_path(p.name)) and os.path.exists(old_path):
            os.remove(old_path)
        if self.config.get("ActiveProfile", "").lower() == name.lower():
            self.config["ActiveProfile"] = p.name
            self.save_config()
        self.log("Info", "Perfil renombrado: %s -> %s" % (name, new_name))
        return p

    def duplicate_profile(self, name: str, new_name: Optional[str] = None) -> Profile:
        new_name = new_name or self.unique_name("%s (copia)" % name)
        if self.exists(new_name):
            raise ValueError("Ya existe un perfil llamado %r." % new_name)
        p = self.load_profile(name)
        p.id, p.name, p.created_utc = str(uuid.uuid4()), new_name, _now()
        for pt in p.points:
            pt.id = str(uuid.uuid4())
        self.save_profile(p)
        self.log("Info", "Perfil duplicado: %s -> %s" % (name, new_name))
        return p

    def delete_profile(self, name: str) -> None:
        os.remove(self._path_for_existing(name))
        self.log("Info", "Perfil eliminado: %s" % name)
        if not self.list_profiles():
            self.create_profile("Pruebas")
        if self.config.get("ActiveProfile", "").lower() == name.lower():
            self.config["ActiveProfile"] = self.list_profiles()[0]["Name"]
            self.save_config()

    def export_profile(self, name: str, path: str) -> str:
        p = self.load_profile(name)
        atomic_write(path, json.dumps(p.to_dict(), indent=2, ensure_ascii=False))
        self.log("Info", "Perfil exportado: %s" % name)
        return path

    def import_profile(self, path: str):
        if os.path.getsize(path) > 2 * 1024 * 1024:
            raise ValueError("El archivo supera 2 MB; no parece un perfil.")
        with open(path, "r", encoding="utf-8-sig") as f:
            p = Profile.from_dict(json.load(f))
        if self.exists(p.name):
            p.name = self.unique_name("%s (importado)" % p.name)
        p.id = str(uuid.uuid4())
        disabled = 0
        if self.check_point:
            for pt in p.points:
                if pt.enabled and (not self.check_point(pt.x, pt.y) or (pt.is_swipe and not self.check_point(pt.end_x, pt.end_y))):
                    pt.enabled = False
                    disabled += 1
        self.save_profile(p)
        self.log("Info", "Perfil importado: %s (puntos desactivados: %d)" % (p.name, disabled))
        return p, disabled

    def ensure_profiles(self) -> Profile:
        if not self.list_profiles():
            for n in ("Trabajo", "Navegacion", "Pruebas"):
                self.create_profile(n)
            p = self.load_profile("Pruebas")
            p.description, p.interval_ms, p.max_cycles = "Perfil seguro para validar: 5 ciclos, 1 s.", 1000, 5
            self.save_profile(p)
        try:
            return self.load_profile(self.config["ActiveProfile"])
        except (KeyError, ValueError, OSError):
            valid = [p for p in self.list_profiles() if p["Valid"]]
            prof = self.load_profile(valid[0]["Name"]) if valid else self.create_profile(self.unique_name("Pruebas"))
            self.config["ActiveProfile"] = prof.name
            self.save_config()
            return prof

    # -- estadísticas -------------------------------------------------------
    STATS_FIELDS = ["StartLocal", "EndLocal", "Profile", "Mode", "Points", "IntervalMs", "Cycles", "Clicks",
                    "Skipped", "ActiveSeconds", "WallSeconds", "DryRun", "EndReason"]

    @property
    def sessions_file(self) -> str:
        return os.path.join(self.logs_dir, "sessions.csv")

    def add_session(self, record: dict) -> None:
        new = not os.path.exists(self.sessions_file)
        fd = os.open(self.sessions_file, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
        with os.fdopen(fd, "a", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, fieldnames=self.STATS_FIELDS, delimiter=";")
            if new:
                w.writeheader()
            w.writerow({k: record.get(k, "") for k in self.STATS_FIELDS})

    def sessions(self) -> List[dict]:
        if not os.path.exists(self.sessions_file):
            return []
        with open(self.sessions_file, "r", encoding="utf-8-sig", newline="") as f:
            return list(csv.DictReader(f, delimiter=";"))

    def stats_summary(self) -> dict:
        s = self.sessions()

        def num(v, t):
            try:
                return t(v)
            except (TypeError, ValueError):
                return t(0)
        return {"Sessions": len(s), "TotalCycles": sum(num(r.get("Cycles"), int) for r in s),
                "TotalClicks": sum(num(r.get("Clicks"), int) for r in s),
                "TotalSeconds": sum(num(r.get("ActiveSeconds"), float) for r in s)}

    def export_stats(self, path: str, delimiter: str = ";") -> str:
        rows = self.sessions()
        if not rows:
            raise ValueError("No hay sesiones registradas para exportar.")
        with open(path, "w", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, fieldnames=self.STATS_FIELDS, delimiter=delimiter)
            w.writeheader()
            w.writerows(rows)
        self.log("Info", "Estadísticas exportadas (%d sesiones)." % len(rows))
        return path


# ----------------------------------------------------------------------------
# INTEGRIDAD (Capa 1)
# ----------------------------------------------------------------------------

def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_manifest(base_dir: str, manifest_name: str = "integrity.sha256") -> dict:
    """Verifica un manifiesto formato sha256sum. Status: Ok | NoManifest | Mismatch."""
    manifest = os.path.join(base_dir, manifest_name)
    if not os.path.exists(manifest):
        return {"Status": "NoManifest", "Failures": [], "Checked": 0}
    failures, checked = [], 0
    with open(manifest, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split(None, 1)
            if len(parts) != 2 or len(parts[0]) != 64:
                failures.append("Línea inválida: %s" % line)
                continue
            expected, rel = parts[0].lower(), parts[1].lstrip("*").strip()
            if ".." in rel.replace("\\", "/").split("/"):
                failures.append("Ruta no permitida: %s" % rel)
                continue
            full = os.path.join(base_dir, *rel.replace("\\", "/").split("/"))
            checked += 1
            if not os.path.exists(full):
                failures.append("Falta: %s" % rel)
            elif sha256_file(full) != expected:
                failures.append("Modificado: %s" % rel)
    return {"Status": "Ok" if not failures else "Mismatch", "Failures": failures, "Checked": checked}
