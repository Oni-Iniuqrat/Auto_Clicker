"""Interpretación y validación de datos (equivalente a App/Modules/Validation.ps1)."""
import math
import re
from collections import OrderedDict
from typing import List, Optional

BUTTONS = ("Left", "Right", "Middle")
BUTTON_NAMES = {"Left": "Izquierdo", "Right": "Derecho", "Middle": "Central"}
THEMES = ("Dark", "Light")
TIMING_MODES = ("AfterClick", "FixedRate")
START_MODES = ("Immediate", "Delayed")
LOG_LEVELS = ("Debug", "Info", "Warn", "Error")
HOTKEY_NAMES = ("F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
                "Pause", "ScrollLock", "Insert", "Home", "End", "PageUp", "PageDown", "Escape")

INTERVAL_PRESETS = OrderedDict([
    ("0.1 s", 100), ("0.25 s", 250), ("0.5 s", 500), ("1 s", 1000), ("2 s", 2000),
    ("3 s", 3000), ("5 s", 5000), ("10 s", 10000), ("30 s", 30000),
])

_NUMBER_RE = re.compile(r"^[+-]?(\d+(\.\d*)?|\.\d+)$")
_INVALID_NAME_CHARS = set('\\/:*?"<>|\0')


def parse_number(text) -> Optional[float]:
    """Interpreta '0.25', '0,25', ' 2 '. Rechaza '1.000,5', NaN e infinito."""
    if text is None:
        return None
    t = str(text).strip()
    if not t:
        return None
    if sum(1 for c in t if c in ".,") > 1:
        return None
    t = t.replace(",", ".")
    if not _NUMBER_RE.match(t):
        return None
    try:
        n = float(t)
    except ValueError:
        return None
    if math.isnan(n) or math.isinf(n):
        return None
    return n


def parse_interval_ms(text, unit: str = "s", min_ms: int = 10, max_ms: int = 86_400_000) -> Optional[int]:
    """Convierte texto a milisegundos. Acepta sufijos 'ms' o 's' en el propio texto."""
    if text is None:
        return None
    t = str(text).strip().lower()
    if not t:
        return None
    if t.endswith("ms"):
        unit, t = "ms", t[:-2].strip()
    elif t.endswith("s"):
        unit, t = "s", t[:-1].strip()
    n = parse_number(t)
    if n is None:
        return None
    ms = n * 1000.0 if unit == "s" else n
    ms = int(math.floor(ms + 0.5))
    if ms < min_ms or ms > max_ms:
        return None
    return ms


def format_interval(ms: int) -> str:
    if ms < 1000:
        return "%d ms" % ms
    s = ("%.3f" % (ms / 1000.0)).rstrip("0").rstrip(".")
    return s + " s"


def preset_name(ms: int) -> str:
    for k, v in INTERVAL_PRESETS.items():
        if v == ms:
            return k
    return "Personalizado"


def format_duration(seconds: float) -> str:
    if seconds is None or seconds < 0:
        return "--:--:--"
    s = int(math.floor(seconds))
    return "%02d:%02d:%02d" % (s // 3600, (s % 3600) // 60, s % 60)


def valid_name(name) -> bool:
    if not isinstance(name, str):
        return False
    if not name.strip() or len(name) > 60:
        return False
    if any(c in _INVALID_NAME_CHARS for c in name):
        return False
    if name.strip() in (".", ".."):
        return False
    return True


def _int_in(value, lo: int, hi: int) -> bool:
    if isinstance(value, bool):
        return False
    if isinstance(value, float):
        if not value.is_integer():
            return False
        value = int(value)
    if isinstance(value, str):
        try:
            value = int(value.strip())
        except ValueError:
            return False
    if not isinstance(value, int):
        return False
    return lo <= value <= hi


def validate_profile_dict(d, check_point=None) -> List[str]:
    """Valida un perfil (dict de JSON). check_point(x, y) -> bool opcional."""
    errors = []  # type: List[str]
    if not isinstance(d, dict):
        return ["El perfil debe ser un objeto JSON."]
    if not valid_name(d.get("Name")):
        errors.append("Nombre de perfil inválido: %r." % d.get("Name"))
    if not _int_in(d.get("SchemaVersion", 3), 1, 3):
        errors.append("SchemaVersion no soportado.")
    if not _int_in(d.get("IntervalMs"), 10, 86_400_000):
        errors.append("IntervalMs fuera de rango (10 - 86400000).")
    if not _int_in(d.get("InitialDelayMs", 0), 0, 3_600_000):
        errors.append("InitialDelayMs fuera de rango.")
    if d.get("Button", "Left") not in BUTTONS:
        errors.append("Button debe ser Left, Right o Middle.")
    if not _int_in(d.get("DoubleClickGapMs", 80), 0, 2000):
        errors.append("DoubleClickGapMs fuera de rango (0 - 2000).")
    for k in ("MaxCycles", "MaxClicks", "MaxDurationSec", "CyclePauseMs"):
        if not _int_in(d.get(k, 0), 0, 1_000_000_000):
            errors.append("%s fuera de rango." % k)
    if d.get("TimingMode", "AfterClick") not in TIMING_MODES:
        errors.append("TimingMode inválido.")
    if d.get("StartMode", "Delayed") not in START_MODES:
        errors.append("StartMode inválido.")
    if not isinstance(d.get("DoubleClick", False), bool):
        errors.append("DoubleClick debe ser booleano.")
    points = d.get("Points", [])
    if points is None:
        points = []
    if not isinstance(points, list):
        errors.append("Points debe ser una lista.")
        points = []
    if len(points) > 500:
        errors.append("Demasiados puntos (máximo 500).")
    ids = set()
    for i, p in enumerate(points, 1):
        if not isinstance(p, dict):
            errors.append("Punto #%d inválido." % i)
            continue
        if not valid_name(p.get("Name")):
            errors.append("Punto #%d: nombre inválido." % i)
        x, y = p.get("X"), p.get("Y")
        if not _int_in(x, -100000, 100000) or not _int_in(y, -100000, 100000):
            errors.append("Punto #%d: coordenadas inválidas." % i)
        elif check_point is not None and not check_point(int(x), int(y)):
            errors.append("Punto #%d (%s,%s) fuera de los monitores actuales." % (i, x, y))
        if not _int_in(p.get("DelayMs", -1), -1, 86_400_000):
            errors.append("Punto #%d: DelayMs inválido." % i)
        act = p.get("Action", "Click")
        if act not in ("Click", "Swipe"):
            errors.append("Punto #%d: Action debe ser Click o Swipe." % i)
        elif act == "Swipe":
            ex, ey = p.get("EndX"), p.get("EndY")
            if not _int_in(ex, -100000, 100000) or not _int_in(ey, -100000, 100000):
                errors.append("Punto #%d: EndX/EndY inválidos." % i)
            elif check_point is not None and not check_point(int(ex), int(ey)):
                errors.append("Punto #%d: fin del arrastre (%s,%s) fuera de los monitores actuales." % (i, ex, ey))
            if not _int_in(p.get("SwipeMs", 300), 50, 5000):
                errors.append("Punto #%d: SwipeMs fuera de rango (50 - 5000)." % i)
        if not isinstance(p.get("Enabled", True), bool):
            errors.append("Punto #%d: Enabled debe ser booleano." % i)
        pid = p.get("Id")
        if pid:
            if pid in ids:
                errors.append("Punto #%d: Id duplicado." % i)
            ids.add(pid)
    return errors


def validate_config_dict(c) -> List[str]:
    """Devuelve las claves inválidas (rutas tipo 'Defaults.IntervalMs')."""
    bad = []
    if c.get("Theme") not in THEMES:
        bad.append("Theme")
    d = c.get("Defaults")
    if not isinstance(d, dict):
        bad.append("Defaults")
    else:
        if not _int_in(d.get("IntervalMs"), 10, 86_400_000):
            bad.append("Defaults.IntervalMs")
        if not _int_in(d.get("InitialDelayMs"), 0, 3_600_000):
            bad.append("Defaults.InitialDelayMs")
        if d.get("Button") not in BUTTONS:
            bad.append("Defaults.Button")
        if not isinstance(d.get("DoubleClick"), bool):
            bad.append("Defaults.DoubleClick")
        if not _int_in(d.get("DoubleClickGapMs"), 0, 2000):
            bad.append("Defaults.DoubleClickGapMs")
    h = c.get("Hotkeys")
    if not isinstance(h, dict):
        bad.append("Hotkeys")
    else:
        for k in ("Stop", "Pause", "Emergency"):
            if h.get(k) not in HOTKEY_NAMES:
                bad.append("Hotkeys." + k)
    if not _int_in(c.get("SafetyMaxCycles"), 1, 1_000_000_000):
        bad.append("SafetyMaxCycles")
    for b in ("ConfirmInfinite", "VerifyPosition", "AutoSave", "VerifyIntegrityOnStart"):
        if not isinstance(c.get(b), bool):
            bad.append(b)
    for k in ("ProfilesDir", "LogsDir"):
        v = c.get(k)
        if not isinstance(v, str) or not v.strip() or "\0" in v:
            bad.append(k)
    if c.get("LogLevel") not in LOG_LEVELS:
        bad.append("LogLevel")
    if c.get("Backend") not in ("auto", "x11", "ydotool", "macos", "dummy"):
        bad.append("Backend")
    return bad
