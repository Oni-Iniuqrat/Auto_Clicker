"""Interfaz de línea de comandos.

- Menú interactivo (`menu`): opciones numéricas, ENTER confirma, 0 regresa/sale.
- Subcomandos no interactivos para scripts y pruebas.
- Sin argumentos: abre la GUI si hay entorno gráfico; si no, el menú.
"""
import argparse
import os
import select
import re
import sys
import time

from . import PRODUCT, REPO_URL, __version__
from .validation import (BUTTON_NAMES, HOTKEY_NAMES, INTERVAL_PRESETS, format_duration, format_interval,
                         parse_interval_ms, valid_name)

EXIT_OK, EXIT_ERROR, EXIT_ARGS = 0, 1, 2


# ----------------------------------------------------------------------------
# utilidades de consola
# ----------------------------------------------------------------------------

def _title(text):
    print()
    print("=" * 60)
    print("  " + text)
    print("=" * 60)


def _clear():
    if sys.stdout.isatty():
        print("\033[2J\033[H", end="")


def _enter():
    input("\nPresiona ENTER para continuar")


def read_choice(max_opt, prompt="Selecciona una opción"):
    while True:
        raw = input(prompt + ": ").strip()
        if raw.isdigit() and 0 <= int(raw) <= max_opt:
            return int(raw)
        print("  Opción inválida. Escribe un número entre 0 y %d y pulsa ENTER." % max_opt)


def read_int(prompt, lo, hi, default=None):
    while True:
        suffix = " [%s]" % default if default is not None else ""
        raw = input("%s (%d a %d)%s: " % (prompt, lo, hi, suffix)).strip()
        if not raw and default is not None:
            return default
        try:
            n = int(raw)
            if lo <= n <= hi:
                return n
        except ValueError:
            pass
        print("  Valor inválido.")


def read_text(prompt, default="", as_name=False):
    while True:
        raw = input("%s%s: " % (prompt, " [%s]" % default if default else "")).strip()
        if not raw:
            if default or not as_name:
                return default
        elif not as_name or valid_name(raw):
            return raw
        print('  Nombre inválido (1-60 caracteres, sin \\ / : * ? " < > |).')


def confirm(message):
    print("\n  " + message)
    return input("  Escribe SI para confirmar: ").strip() == "SI"


def read_interval(current):
    keys = list(INTERVAL_PRESETS)
    for i, k in enumerate(keys, 1):
        print("  [%d] %s" % (i, k))
    n = len(keys)
    print("  [%d] Personalizado en segundos (acepta 0,25 o 0.25)" % (n + 1))
    print("  [%d] Personalizado en milisegundos" % (n + 2))
    print("  [0] Regresar")
    c = read_choice(n + 2)
    if c == 0:
        return None
    if c <= n:
        return INTERVAL_PRESETS[keys[c - 1]]
    unit = "s" if c == n + 1 else "ms"
    while True:
        ms = parse_interval_ms(input("  Intervalo en %s (actual %s): " % (unit, format_interval(current))), unit)
        if ms is not None:
            if ms < 50:
                print("  Aviso: intervalos menores a 50 ms pueden saturar la aplicación destino.")
            return ms
        print("  Valor inválido (mínimo 10 ms, máximo 24 h).")


class _KeyReader:
    """Lectura no bloqueante de teclas en la consola POSIX (Q/P/ESPACIO)."""

    def __init__(self):
        self.enabled = sys.stdin.isatty() and os.name == "posix"
        self._old = None

    def __enter__(self):
        if self.enabled:
            import termios
            import tty
            try:
                self._old = termios.tcgetattr(sys.stdin)
                tty.setcbreak(sys.stdin.fileno())
            except termios.error:
                self.enabled = False
        return self

    def __exit__(self, *a):
        if self.enabled and self._old is not None:
            import termios
            termios.tcsetattr(sys.stdin, termios.TCSADRAIN, self._old)

    def read(self):
        if not self.enabled:
            return None
        r, _, _ = select.select([sys.stdin], [], [], 0)
        if r:
            return sys.stdin.read(1)
        return None


# ----------------------------------------------------------------------------
# ejecución con monitor
# ----------------------------------------------------------------------------

def run_plan(app, plan, assume_yes=False):
    cfg = app.store.config
    errors = app.engine.validate(plan)
    if errors:
        print("  No se puede iniciar: " + " ".join(errors))
        return None
    if plan.is_infinite() and cfg["ConfirmInfinite"] and not assume_yes:
        if not confirm("EJECUCIÓN CONTINUA sin límite (tope de seguridad: %d ciclos)." % cfg["SafetyMaxCycles"]):
            return None
    hk = cfg["Hotkeys"]
    keys_note = "%s detener | %s pausa | %s emergencia | " % (hk["Stop"], hk["Pause"], hk["Emergency"]) if app.backend.can_poll_keys else ""
    print("\n  %sQ/ESC detener, P/ESPACIO pausa, Ctrl+C detener" % keys_note)
    if plan.dry_run:
        print("  MODO SIMULACIÓN: el cursor se mueve pero NO se hace clic.")
    app.start(plan, "CLI")
    try:
        with _KeyReader() as kr:
            while app.engine.busy:
                time.sleep(0.2)
                app.pump_events()
                s = app.snapshot()
                line = "  [%s] Ciclos %d | Clics %d | Punto: %s | Siguiente en %.2f s | Transcurrido %s | Restante %s" % (
                    s["StateText"], s["Cycles"], s["Clicks"], s["CurrentPoint"], s["RemainingMs"] / 1000.0,
                    s["Elapsed"], s["Remaining"])
                width = 119
                try:
                    width = os.get_terminal_size().columns - 1
                except OSError:
                    pass
                sys.stdout.write("\r" + line[:width].ljust(width))
                sys.stdout.flush()
                k = kr.read()
                if k and k.lower() in ("q", "\x1b"):
                    app.engine.stop("Detenido desde la consola")
                elif k and k.lower() in ("p", " "):
                    app.engine.toggle_pause()
    except KeyboardInterrupt:
        app.engine.stop("Interrumpido (Ctrl+C)")
    finally:
        if app.engine.busy:
            app.engine.stop("Interrumpido")
            app.engine.join(2)
        app.backend.release_all()
        print()
    rec = app.complete_session()
    s = app.snapshot()
    _title("AUTOMATIZACIÓN FINALIZADA")
    print("  Motivo:   %s" % s["EndReason"])
    print("  Ciclos:   %d" % s["Cycles"])
    print("  Clics:    %d" % s["Clicks"])
    if s["Skipped"]:
        print("  Omitidos: %d" % s["Skipped"])
    print("  Tiempo:   %s activo / %s total" % (format_duration(s["ActiveSeconds"]), format_duration(s["WallSeconds"])))
    if s["LastError"]:
        print("  Error:    %s" % s["LastError"])
    return rec


# ----------------------------------------------------------------------------
# menú interactivo
# ----------------------------------------------------------------------------

def _header(app):
    p = app.profile
    hk = app.store.config["Hotkeys"]
    left, top, right, bottom = app.backend.virtual_bounds()
    _title("%s v%s  (CLI)" % (PRODUCT, __version__))
    print("  Perfil activo : %s" % p.name)
    print("  Intervalo     : %s   Espera inicial: %s   Inicio: %s" % (
        format_interval(p.interval_ms), format_interval(p.initial_delay_ms),
        "inmediato" if p.start_mode == "Immediate" else "con espera"))
    print("  Botón         : %s   Tipo: %s   Cadencia: %s" % (
        BUTTON_NAMES[p.button], "doble clic" if p.double_click else "clic sencillo",
        "fija" if p.timing_mode == "FixedRate" else "intervalo tras clic"))
    print("  Límites       : ciclos %s | clics %s | duración %s" % (
        p.max_cycles or "infinito", p.max_clicks or "-", format_duration(p.max_duration_sec) if p.max_duration_sec else "-"))
    print("  Puntos        : %d activos de %d" % (sum(1 for x in p.points if x.enabled), len(p.points)))
    print("  Escritorio    : X %d..%d  Y %d..%d" % (left, right, top, bottom))
    print("  Backend       : %s" % app.backend_msg)
    print("  Atajos        : %s detener | %s pausa | %s emergencia" % (hk["Stop"], hk["Pause"], hk["Emergency"]))
    print()


def _points_table(app):
    pts = app.profile.points
    if not pts:
        print("  (sin puntos registrados)")
        return
    print("  %-4s %-24s %8s %8s %-7s %-10s %s" % ("#", "Nombre", "X", "Y", "Activo", "Retardo", "Monitor / acción"))
    for p in pts:
        print("  %-4d %-24s %8d %8d %-7s %-10s %s" % (
            p.order, p.name[:24], p.x, p.y, "Sí" if p.enabled else "No",
            "(perfil)" if p.delay_ms < 0 else "%d ms" % p.delay_ms,
            app.monitor_label(p.x, p.y) + (" | " + p.action_text() if p.is_swipe else "")))


def _pick_point(app):
    pts = app.profile.points
    if not pts:
        print("  No hay puntos.")
        return None
    _points_table(app)
    n = read_int("  Número del punto (0 = cancelar)", 0, len(pts))
    return None if n == 0 else pts[n - 1]


def menu_points(app):
    while True:
        _clear()
        _title("ADMINISTRADOR DE PUNTOS")
        _points_table(app)
        print()
        opts = ["Capturar posición haciendo clic (o F9)", "Guardar posición actual del cursor",
                "Introducir coordenadas manualmente", "Editar coordenadas / retardo", "Renombrar",
                "Activar / desactivar", "Duplicar", "Subir en el orden", "Bajar en el orden", "Eliminar (uno, varios o todos)",
                "Probar posición (mueve el cursor, sin clic)", "Capturar macro (clics y arrastres con sus tiempos)"]
        for i, o in enumerate(opts, 1):
            print("  [%d] %s" % (i, o))
        print("  [0] Regresar")
        c = read_choice(len(opts))
        try:
            if c == 0:
                return
            if c == 1:
                print("\n  Mueve el cursor y haz CLIC IZQUIERDO o pulsa F9 (sin clic). ESC cancela.")
                pos = app.wait_capture()
                if pos is None:
                    print("  Captura cancelada.")
                else:
                    print("  Capturado: X=%d Y=%d (%s)" % (pos[0], pos[1], app.monitor_label(*pos)))
                    app.add_point(pos[0], pos[1], read_text("  Nombre del punto", app.profile.next_point_name(), True))
                _enter()
            elif c == 2:
                x, y = app.backend.position()
                print("  Posición actual: X=%d Y=%d" % (x, y))
                app.add_point(x, y, read_text("  Nombre del punto", app.profile.next_point_name(), True))
            elif c == 3:
                l, t, r, b = app.backend.virtual_bounds()
                x = read_int("  Coordenada X", l, r)
                y = read_int("  Coordenada Y", t, b)
                app.add_point(x, y, read_text("  Nombre del punto", app.profile.next_point_name(), True))
            elif c == 12:
                print("\n  Haz clics y arrastres en secuencia; F9 = posición sin clic. ESC termina y guarda.")
                pts = app.wait_macro()
                if pts:
                    app.add_points(pts)
                    for q in pts:
                        print("  %s (%d,%d) %s · retardo %s" % (q.name, q.x, q.y, q.action_text(), "perfil" if q.delay_ms < 0 else "%d ms" % q.delay_ms))
                else:
                    print("  Macro sin acciones.")
                _enter()
            elif c == 10:
                print("  1 = Un punto   2 = Varios (números separados por comas)   3 = Todos")
                k = read_int("  Opción", 1, 3, 1)
                if k == 1:
                    pt = _pick_point(app)
                    if pt is not None and confirm("Eliminar el punto '%s'." % pt.name):
                        app.remove_point(pt.id)
                elif k == 2:
                    nums = {int(v) for v in re.findall(r"\d+", read_text("  Números de los puntos (ej.: 1,3,5)", ""))}
                    ids = [q.id for q in app.profile.points if q.order in nums]
                    if ids and confirm("Eliminar %d punto(s)." % len(ids)):
                        app.remove_points(ids)
                elif app.profile.points and confirm("Eliminar TODOS los puntos (%d) del perfil." % len(app.profile.points)):
                    app.remove_points([q.id for q in app.profile.points])
            elif c in (4, 5, 6, 7, 8, 9, 11):
                pt = _pick_point(app)
                if pt is None:
                    continue
                if c == 4:
                    l, t, r, b = app.backend.virtual_bounds()
                    nx, ny = read_int("  Nueva X", l, r, pt.x), read_int("  Nueva Y", t, b, pt.y)
                    dl = read_int("  Retardo propio en ms (-1 = intervalo del perfil)", -1, 86_400_000, pt.delay_ms)
                    print("  Acción: 1 = Clic   2 = Arrastre (pulsar, mover y soltar)")
                    if read_int("  Acción", 1, 2, 2 if pt.is_swipe else 1) == 2:
                        app.edit_point(pt.id, x=nx, y=ny, delay_ms=dl, action="Swipe",
                                       end_x=read_int("  Fin X del arrastre", l, r, pt.end_x if pt.is_swipe else nx),
                                       end_y=read_int("  Fin Y del arrastre", t, b, pt.end_y if pt.is_swipe else ny),
                                       swipe_ms=read_int("  Duración del arrastre en ms", 50, 5000, pt.swipe_ms))
                    else:
                        app.edit_point(pt.id, x=nx, y=ny, delay_ms=dl, action="Click")
                elif c == 5:
                    app.edit_point(pt.id, name=read_text("  Nuevo nombre", pt.name, True))
                elif c == 6:
                    app.edit_point(pt.id, enabled=not pt.enabled)
                elif c == 7:
                    app.duplicate_point(pt.id)
                elif c == 8:
                    app.move_point(pt.id, -1)
                elif c == 9:
                    app.move_point(pt.id, 1)
                elif c == 11:
                    ok = app.test_point(pt.x, pt.y)
                    print("  Cursor en (%d,%d). Verificado: %s. No se generó ningún clic." % (pt.x, pt.y, ok))
                    _enter()
        except (ValueError, KeyError, RuntimeError, OSError) as exc:
            print("  Error: %s" % exc)
            _enter()


def menu_profiles(app):
    while True:
        _clear()
        _title("PERFILES")
        lst = app.store.list_profiles()
        for i, p in enumerate(lst, 1):
            mark = "*" if p["Name"].lower() == app.profile.name.lower() else " "
            print("  %s %2d. %-30s %3d puntos%s" % (mark, i, p["Name"], p["Points"], "" if p["Valid"] else "  [INVÁLIDO]"))
        print()
        opts = ["Seleccionar perfil activo", "Crear perfil", "Renombrar", "Duplicar", "Eliminar",
                "Exportar a archivo JSON", "Importar desde archivo JSON"]
        for i, o in enumerate(opts, 1):
            print("  [%d] %s" % (i, o))
        print("  [0] Regresar")
        c = read_choice(len(opts))
        try:
            if c == 0:
                return
            sel = None
            if c in (1, 3, 4, 5, 6):
                n = read_int("  Número de perfil (0 = cancelar)", 0, len(lst))
                if n == 0:
                    continue
                sel = lst[n - 1]["Name"]
            if c == 1:
                app.select_profile(sel)
            elif c == 2:
                name = read_text("  Nombre del nuevo perfil", as_name=True)
                if name:
                    app.store.create_profile(name)
                    app.select_profile(name)
            elif c == 3:
                new = read_text("  Nuevo nombre", sel, True)
                r = app.store.rename_profile(sel, new)
                if app.profile.name.lower() == sel.lower():
                    app.select_profile(r.name)
            elif c == 4:
                print("  Creado: %s" % app.store.duplicate_profile(sel).name)
                _enter()
            elif c == 5 and confirm("Eliminar el perfil '%s' y su archivo." % sel):
                was = app.profile.name.lower() == sel.lower()
                app.store.delete_profile(sel)
                if was:
                    app.profile = app.store.ensure_profiles()
            elif c == 6:
                from .storage import file_slug
                path = read_text("  Ruta de destino", os.path.join(os.path.expanduser("~"), file_slug(sel)))
                app.store.export_profile(sel, os.path.expanduser(path))
                print("  Exportado a: %s" % path)
                _enter()
            elif c == 7:
                path = read_text("  Ruta del archivo JSON").strip('"\'')
                if path:
                    p, dis = app.store.import_profile(os.path.expanduser(path))
                    print("  Importado: %s. Puntos desactivados (fuera de pantalla): %d" % (p.name, dis))
                    _enter()
        except (ValueError, KeyError, OSError) as exc:
            print("  Error: %s" % exc)
            _enter()


def menu_execution(app):
    while True:
        _clear()
        _header(app)
        _title("CONFIGURACIÓN DE EJECUCIÓN (perfil activo)")
        opts = ["Intervalo entre clics", "Espera inicial y modo de inicio", "Botón del mouse",
                "Clic sencillo / doble clic", "Límites: ciclos, clics y duración", "Pausa adicional entre ciclos",
                "Modo de cadencia"]
        for i, o in enumerate(opts, 1):
            print("  [%d] %s" % (i, o))
        print("  [0] Regresar")
        c = read_choice(len(opts))
        p = app.profile
        if c == 0:
            return
        if c == 1:
            ms = read_interval(p.interval_ms)
            if ms is not None:
                p.interval_ms = ms
        elif c == 2:
            print("  [1] Iniciar inmediatamente  [2] Iniciar después de una espera  [0] Regresar")
            m = read_choice(2)
            if m == 1:
                p.start_mode = "Immediate"
            elif m == 2:
                p.start_mode = "Delayed"
                p.initial_delay_ms = read_int("  Espera inicial en segundos", 0, 3600, p.initial_delay_ms // 1000) * 1000
        elif c == 3:
            print("  [1] Izquierdo  [2] Derecho  [3] Central  [0] Regresar")
            b = read_choice(3)
            if b:
                p.button = ("Left", "Right", "Middle")[b - 1]
        elif c == 4:
            print("  [1] Clic sencillo  [2] Doble clic  [0] Regresar")
            t = read_choice(2)
            if t == 1:
                p.double_click = False
            elif t == 2:
                p.double_click = True
                p.double_click_gap_ms = read_int("  Separación entre clics en ms (0 = simultáneo)", 0, 2000, p.double_click_gap_ms)
        elif c == 5:
            p.max_cycles = read_int("  Cantidad de ciclos (0 = sin límite)", 0, 1_000_000_000, p.max_cycles)
            p.max_clicks = read_int("  Cantidad máxima de clics (0 = sin límite)", 0, 1_000_000_000, p.max_clicks)
            p.max_duration_sec = read_int("  Duración máxima en segundos (0 = sin límite)", 0, 604800, p.max_duration_sec)
        elif c == 6:
            p.cycle_pause_ms = read_int("  Pausa extra al terminar cada ciclo, en ms", 0, 86_400_000, p.cycle_pause_ms)
        elif c == 7:
            print("  [1] Intervalo tras clic  [2] Cadencia fija (compensada, sin deriva)  [0] Regresar")
            t = read_choice(2)
            if t:
                p.timing_mode = ("AfterClick", "FixedRate")[t - 1]
        app.save_profile()


def menu_position(app):
    _clear()
    _title("POSICIÓN ACTUAL DEL CURSOR (ENTER/0/ESC regresar, G guardar)")
    if not app.backend.can_read_position:
        print("  Este backend no puede leer la posición (Wayland).")
        _enter()
        return
    with _KeyReader() as kr:
        if not kr.enabled:
            x, y = app.backend.position()
            print("  X: %d  Y: %d  (%s)" % (x, y, app.monitor_label(x, y)))
            _enter()
            return
        while True:
            x, y = app.backend.position()
            sys.stdout.write("\r  X: %6d   Y: %6d   %-30s" % (x, y, app.monitor_label(x, y)))
            sys.stdout.flush()
            k = kr.read()
            if k in ("\n", "\r", "0", "\x1b"):
                break
            if k and k.lower() == "g":
                kr.__exit__()
                print()
                app.add_point(x, y, read_text("  Nombre del punto", app.profile.next_point_name(), True))
                print("  Guardado.")
                kr.__enter__()
            time.sleep(0.1)
    print()


def menu_stats(app):
    while True:
        _clear()
        _title("ESTADÍSTICAS")
        s = app.store.stats_summary()
        print("  Sesiones: %d   Ciclos: %d   Clics: %d   Tiempo activo: %s" % (
            s["Sessions"], s["TotalCycles"], s["TotalClicks"], format_duration(s["TotalSeconds"])))
        print()
        for r in app.store.sessions()[-10:]:
            print("  %s  %-16s ciclos %6s clics %7s  %s" % (r["StartLocal"], r["Profile"], r["Cycles"], r["Clicks"], r["EndReason"]))
        print("\n  [1] Exportar a CSV\n  [0] Regresar")
        if read_choice(1) == 0:
            return
        try:
            default = os.path.join(app.store.logs_dir, "estadisticas-%s.csv" % time.strftime("%Y%m%d-%H%M"))
            path = os.path.expanduser(read_text("  Ruta del CSV", default))
            app.store.export_stats(path)
            print("  Exportado: %s" % path)
        except (ValueError, OSError) as exc:
            print("  Error: %s" % exc)
        _enter()


def menu_settings(app):
    while True:
        _clear()
        c_ = app.store.config
        d = c_["Defaults"]
        _title("CONFIGURACIÓN GENERAL")
        print("  Tema: %s | Atajos: %s/%s/%s | Tope de ciclos: %d | Backend: %s" % (
            c_["Theme"], c_["Hotkeys"]["Stop"], c_["Hotkeys"]["Pause"], c_["Hotkeys"]["Emergency"],
            c_["SafetyMaxCycles"], c_["Backend"]))
        print("  Predeterminados: %s, espera %s, botón %s, doble %s" % (
            format_interval(d["IntervalMs"]), format_interval(d["InitialDelayMs"]), BUTTON_NAMES[d["Button"]], d["DoubleClick"]))
        print("  Confirmar infinito: %s | Verificar posición: %s | Integridad al iniciar: %s" % (
            c_["ConfirmInfinite"], c_["VerifyPosition"], c_["VerifyIntegrityOnStart"]))
        print("  Datos: %s" % app.store.data_dir)
        print()
        opts = ["Tema (oscuro/claro, aplica a la GUI)", "Atajos de teclado", "Valores predeterminados",
                "Límite de seguridad de ciclos", "Confirmar ejecución infinita (activar/desactivar)",
                "Verificar posición antes de cada clic (activar/desactivar)", "Carpetas de perfiles y registros",
                "Verificar integridad al iniciar (activar/desactivar)", "Backend de entrada (auto/x11/ydotool/macos)",
                "Restaurar valores predeterminados"]
        for i, o in enumerate(opts, 1):
            print("  [%d] %s" % (i, o))
        print("  [0] Regresar")
        c = read_choice(len(opts))
        try:
            if c == 0:
                return
            if c == 1:
                c_["Theme"] = "Light" if c_["Theme"] == "Dark" else "Dark"
            elif c == 2:
                print("  Teclas disponibles: " + ", ".join(HOTKEY_NAMES))
                new = {}
                for k, label in (("Stop", "Detener"), ("Pause", "Pausar/Reanudar"), ("Emergency", "Emergencia")):
                    v = read_text("  Tecla para " + label, c_["Hotkeys"][k])
                    if v not in HOTKEY_NAMES:
                        raise ValueError("Tecla no válida: %s" % v)
                    new[k] = v
                if len(set(new.values())) < 3:
                    raise ValueError("Las tres teclas deben ser distintas.")
                c_["Hotkeys"].update(new)
            elif c == 3:
                ms = read_interval(d["IntervalMs"])
                if ms is not None:
                    d["IntervalMs"] = ms
                d["InitialDelayMs"] = read_int("  Espera inicial (s)", 0, 3600, d["InitialDelayMs"] // 1000) * 1000
                print("  Botón: [1] Izquierdo [2] Derecho [3] Central")
                b = read_choice(3)
                if b:
                    d["Button"] = ("Left", "Right", "Middle")[b - 1]
                d["DoubleClick"] = confirm("¿Usar doble clic por defecto?")
            elif c == 4:
                c_["SafetyMaxCycles"] = read_int("  Tope de seguridad de ciclos", 1, 1_000_000_000, c_["SafetyMaxCycles"])
            elif c == 5:
                c_["ConfirmInfinite"] = not c_["ConfirmInfinite"]
            elif c == 6:
                c_["VerifyPosition"] = not c_["VerifyPosition"]
            elif c == 7:
                c_["ProfilesDir"] = read_text("  Carpeta de perfiles (relativa a la carpeta de datos o absoluta)", c_["ProfilesDir"])
                c_["LogsDir"] = read_text("  Carpeta de registros", c_["LogsDir"])
                app.store.save_config()
                app.store.apply_dirs()
                app.profile = app.store.ensure_profiles()
            elif c == 8:
                c_["VerifyIntegrityOnStart"] = not c_["VerifyIntegrityOnStart"]
            elif c == 9:
                v = read_text("  Backend", c_["Backend"])
                if v not in ("auto", "x11", "ydotool", "macos"):
                    raise ValueError("Backend no válido.")
                c_["Backend"] = v
                print("  Se aplicará al reiniciar la aplicación.")
                _enter()
            elif c == 10 and confirm("Restaurar toda la configuración general."):
                app.store.reset_config()
            app.store.save_config()
        except (ValueError, OSError) as exc:
            print("  Error: %s" % exc)
            _enter()


def show_info(app):
    _title("INFORMACIÓN DEL SISTEMA")
    import platform
    print("  Versión    : %s v%s" % (PRODUCT, __version__))
    print("  Python     : %s (%s)" % (platform.python_version(), platform.machine()))
    print("  Sistema    : %s %s" % (platform.system(), platform.release()))
    print("  Backend    : %s" % app.backend_msg)
    integ = app.verify_integrity()
    print("  Integridad : %s (%d archivos)" % (integ["Status"], integ["Checked"]))
    for f in integ["Failures"]:
        print("     - %s" % f)
    l, t, r, b = app.backend.virtual_bounds()
    print("  Escritorio : X %d..%d  Y %d..%d" % (l, r, t, b))
    for m in app.backend.monitors():
        print("     %s" % m.describe())
    print("  Datos      : %s" % app.store.data_dir)
    print("  Red        : esta aplicación no realiza conexiones de red.")
    print("  Proyecto   : %s" % REPO_URL)


def interactive_menu(app):
    while True:
        _clear()
        _header(app)
        opts = ["Iniciar automatización", "Simulación (mueve el cursor sin hacer clic)", "Administrar puntos",
                "Perfiles", "Configurar ejecución del perfil", "Posición actual del cursor", "Estadísticas",
                "Configuración general", "Información, monitores e integridad"]
        for i, o in enumerate(opts, 1):
            print("  [%d] %s" % (i, o))
        print("  [0] Salir")
        c = read_choice(len(opts))
        try:
            if c == 0:
                app.store.log("Info", "Salida desde CLI.")
                return
            if c in (1, 2):
                run_plan(app, app.make_plan(dry_run=(c == 2)))
                _enter()
            elif c == 3:
                menu_points(app)
            elif c == 4:
                menu_profiles(app)
            elif c == 5:
                menu_execution(app)
            elif c == 6:
                menu_position(app)
            elif c == 7:
                menu_stats(app)
            elif c == 8:
                menu_settings(app)
            elif c == 9:
                show_info(app)
                _enter()
        except (ValueError, KeyError, RuntimeError, OSError) as exc:
            print("  Error: %s" % exc)
            app.store.log("Error", str(exc))
            _enter()


# ----------------------------------------------------------------------------
# argparse
# ----------------------------------------------------------------------------

def build_parser():
    ap = argparse.ArgumentParser(prog="autoclicker", description="%s v%s" % (PRODUCT, __version__))
    ap.add_argument("--version", action="version", version="%s %s" % (PRODUCT, __version__))
    ap.add_argument("--data-dir", help="carpeta de datos (por defecto: portable o del usuario)")
    ap.add_argument("--backend", choices=["auto", "x11", "ydotool", "macos", "dummy"], help="backend de entrada")
    ap.add_argument("--no-integrity", action="store_true", help="omitir verificación SHA-256 al iniciar")
    sub = ap.add_subparsers(dest="cmd")
    sub.add_parser("gui", help="interfaz gráfica (Tk)")
    sub.add_parser("menu", help="menú interactivo de consola")
    for name in ("run", "simulate"):
        r = sub.add_parser(name, help="ejecutar un perfil" if name == "run" else "igual que run, sin clics")
        r.add_argument("-p", "--profile")
        r.add_argument("--cycles", type=int)
        r.add_argument("--clicks", type=int)
        r.add_argument("--duration", type=float, help="segundos")
        r.add_argument("--interval", help="segundos (acepta 0,25) o con sufijo ms")
        r.add_argument("--immediate", action="store_true", help="sin espera inicial")
        r.add_argument("-y", "--yes", action="store_true", help="confirmar ejecución sin límites")
    pr = sub.add_parser("profiles", help="gestión de perfiles")
    pr.add_argument("action", choices=["list", "show", "new", "rename", "duplicate", "delete", "export", "import", "select"])
    pr.add_argument("name", nargs="?")
    pr.add_argument("target", nargs="?", help="nuevo nombre o ruta de archivo")
    pt = sub.add_parser("points", help="gestión de puntos")
    pt.add_argument("action", choices=["list", "add", "capture", "remove", "test"])
    pt.add_argument("-p", "--profile")
    pt.add_argument("-n", "--name")
    pt.add_argument("-x", type=int)
    pt.add_argument("-y", type=int)
    pt.add_argument("--index", type=int, help="número del punto (remove/test)")
    sub.add_parser("position", help="posición actual del cursor")
    sub.add_parser("monitors", help="monitores y escritorio virtual")
    sub.add_parser("info", help="información del sistema")
    sub.add_parser("verify", help="verificar integridad (integrity.sha256)")
    st = sub.add_parser("stats", help="estadísticas")
    st.add_argument("action", choices=["show", "export"])
    st.add_argument("-o", "--output")
    cf = sub.add_parser("config", help="configuración general")
    cf.add_argument("action", choices=["show", "set", "reset"])
    cf.add_argument("key", nargs="?")
    cf.add_argument("value", nargs="?")
    return ap


def _has_display():
    if sys.platform == "darwin":
        return True
    return bool(os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY"))


def main(argv=None):
    args = build_parser().parse_args(argv)
    from .app import App
    cmd = args.cmd or ("gui" if _has_display() else "menu")
    try:
        app = App(args.data_dir, args.backend, skip_integrity=args.no_integrity)
    except Exception as exc:  # noqa: BLE001
        print("ERROR al iniciar: %s" % exc, file=sys.stderr)
        return EXIT_ERROR
    if app.integrity["Status"] == "Mismatch":
        print("ADVERTENCIA DE INTEGRIDAD: archivos modificados respecto al manifiesto:", file=sys.stderr)
        for f in app.integrity["Failures"]:
            print("  - " + f, file=sys.stderr)
    try:
        return _dispatch(app, args, cmd)
    except (ValueError, KeyError, RuntimeError, OSError) as exc:
        print("Error: %s" % exc, file=sys.stderr)
        app.store.log("Error", str(exc))
        return EXIT_ERROR
    finally:
        app.shutdown()


def _get_profile(app, name):
    return app.store.load_profile(name) if name else app.profile


def _dispatch(app, args, cmd):
    import json
    if cmd == "gui":
        try:
            from .gui_tk import run_gui
        except ImportError as exc:
            print("No se pudo cargar Tk (%s). Instale python3-tk o use el modo 'menu'." % exc, file=sys.stderr)
            return EXIT_ERROR
        run_gui(app)
        return EXIT_OK
    if cmd == "menu":
        interactive_menu(app)
        return EXIT_OK
    if cmd in ("run", "simulate"):
        prof = _get_profile(app, args.profile)
        iv = None
        if args.interval:
            iv = parse_interval_ms(args.interval, "s")
            if iv is None:
                print("Intervalo inválido: %s" % args.interval, file=sys.stderr)
                return EXIT_ARGS
        plan = app.make_plan(prof, cycles=args.cycles, clicks=args.clicks, duration=args.duration, interval_ms=iv,
                             immediate=args.immediate, dry_run=(cmd == "simulate"))
        if plan.is_infinite() and not args.yes:
            print("Ejecución sin límites: agregue --yes para confirmar o use --cycles/--duration.", file=sys.stderr)
            return EXIT_ARGS
        rec = run_plan(app, plan, assume_yes=args.yes)
        if rec is None or app.engine.state == "Error":
            return EXIT_ERROR
        return EXIT_OK
    if cmd == "profiles":
        a, st = args.action, app.store
        if a == "list":
            for p in st.list_profiles():
                print("%-30s %4d puntos  %s  %s" % (p["Name"], p["Points"], "ok" if p["Valid"] else "INVÁLIDO", p["File"]))
            return EXIT_OK
        if a == "import":
            if not args.name:
                return _need("ruta del archivo")
            p, dis = st.import_profile(args.name)
            print("Importado: %s (puntos desactivados: %d)" % (p.name, dis))
            return EXIT_OK
        if not args.name:
            return _need("nombre del perfil")
        if a == "show":
            print(json.dumps(st.load_profile(args.name).to_dict(), indent=2, ensure_ascii=False))
        elif a == "new":
            st.create_profile(args.name)
            print("Perfil creado: %s" % args.name)
        elif a == "rename":
            if not args.target:
                return _need("nuevo nombre")
            st.rename_profile(args.name, args.target)
        elif a == "duplicate":
            print("Creado: %s" % st.duplicate_profile(args.name, args.target).name)
        elif a == "delete":
            st.delete_profile(args.name)
        elif a == "export":
            if not args.target:
                return _need("ruta de destino")
            st.export_profile(args.name, args.target)
            print("Exportado: %s" % args.target)
        elif a == "select":
            app.select_profile(args.name)
        return EXIT_OK
    if cmd == "points":
        prof = _get_profile(app, args.profile)
        app.profile = prof
        if args.action == "list":
            _points_table(app)
        elif args.action == "add":
            if args.x is None or args.y is None:
                return _need("-x y -y")
            pt = app.add_point(args.x, args.y, args.name)
            print("Punto agregado a %s: %s (%d,%d)" % (prof.name, pt.name, pt.x, pt.y))
        elif args.action == "capture":
            print("Haz clic izquierdo o pulsa F9 en la posición deseada (ESC cancela)...")
            pos = app.wait_capture()
            if pos is None:
                print("Cancelado.")
                return EXIT_ERROR
            pt = app.add_point(pos[0], pos[1], args.name)
            print("Punto capturado: %s (%d,%d)" % (pt.name, pt.x, pt.y))
        else:
            if not args.index or not 1 <= args.index <= len(prof.points):
                return _need("--index válido")
            pt = prof.points[args.index - 1]
            if args.action == "remove":
                app.remove_point(pt.id)
            else:
                print("Cursor movido sin clic. Verificado: %s" % app.test_point(pt.x, pt.y))
        return EXIT_OK
    if cmd == "position":
        x, y = app.backend.position()
        print("X=%d Y=%d (%s)" % (x, y, app.monitor_label(x, y)))
        return EXIT_OK
    if cmd == "monitors":
        l, t, r, b = app.backend.virtual_bounds()
        print("Escritorio virtual: X %d..%d  Y %d..%d" % (l, r, t, b))
        for m in app.backend.monitors():
            print("  " + m.describe())
        return EXIT_OK
    if cmd == "info":
        show_info(app)
        return EXIT_OK
    if cmd == "verify":
        r = app.verify_integrity()
        print("Integridad: %s (%d archivos)" % (r["Status"], r["Checked"]))
        for f in r["Failures"]:
            print("  " + f)
        return EXIT_ERROR if r["Status"] == "Mismatch" else EXIT_OK
    if cmd == "stats":
        if args.action == "show":
            s = app.store.stats_summary()
            print("Sesiones: %d  Ciclos: %d  Clics: %d  Tiempo activo: %s" % (
                s["Sessions"], s["TotalCycles"], s["TotalClicks"], format_duration(s["TotalSeconds"])))
        else:
            out = args.output or os.path.join(app.store.logs_dir, "estadisticas-%s.csv" % time.strftime("%Y%m%d-%H%M"))
            print("Exportado: %s" % app.store.export_stats(out))
        return EXIT_OK
    if cmd == "config":
        c_ = app.store.config
        if args.action == "show":
            print(json.dumps(c_, indent=2, ensure_ascii=False))
        elif args.action == "reset":
            app.store.reset_config()
        else:
            if not args.key or args.value is None:
                return _need("clave y valor (ej.: config set Theme Light)")
            _set_config(c_, args.key, args.value)
            app.store.save_config()
            print("%s = %s" % (args.key, args.value))
        return EXIT_OK
    return EXIT_ARGS


def _need(what):
    print("Falta: %s" % what, file=sys.stderr)
    return EXIT_ARGS


def _set_config(cfg, key, raw):
    parts = key.split(".")
    target = cfg
    for p in parts[:-1]:
        if p not in target or not isinstance(target[p], dict):
            raise KeyError("Clave desconocida: %s" % key)
        target = target[p]
    leaf = parts[-1]
    if leaf not in target:
        raise KeyError("Clave desconocida: %s" % key)
    old = target[leaf]
    if isinstance(old, bool):
        val = raw.strip().lower() in ("1", "true", "si", "sí", "yes", "on")
    elif isinstance(old, int):
        val = int(raw)
    else:
        val = raw
    target[leaf] = val
