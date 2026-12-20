"""Interfaz gráfica Tk (Linux / macOS). Misma funcionalidad que la GUI WPF de Windows.

El motor corre en su propio hilo; la ventana solo consulta su estado cada
100 ms con root.after(), por lo que nunca se congela.
"""
import subprocess
import sys
import time
import tkinter as tk
from tkinter import filedialog, messagebox, simpledialog, ttk

from . import PRODUCT, __version__
from .app import MacroRecorder, macro_to_points
from .storage import file_slug
from .validation import (BUTTON_NAMES, HOTKEY_NAMES, INTERVAL_PRESETS, LOG_LEVELS, format_duration, format_interval,
                         parse_interval_ms, preset_name)

PALETTES = {
    "Dark": {"bg": "#16181D", "panel": "#1E2128", "card": "#262A33", "input": "#2E333D", "fg": "#E8EAED",
             "muted": "#9AA0A6", "line": "#3A3F4B", "accent": "#4C8DFF", "ok": "#2EBD6B", "warn": "#F0A429",
             "err": "#E5484D", "idle": "#6B7280"},
    "Light": {"bg": "#F3F4F6", "panel": "#FFFFFF", "card": "#E9ECF1", "input": "#FFFFFF", "fg": "#111827",
              "muted": "#5F6773", "line": "#C9CED6", "accent": "#1F6FEB", "ok": "#16A34A", "warn": "#D97706",
              "err": "#DC2626", "idle": "#9CA3AF"},
}
BUTTON_KEYS = ("Left", "Right", "Middle")


class MainWindow:
    def __init__(self, app):
        self.app = app
        app.mode = "GUI"
        self.root = tk.Tk()
        self.root.title("%s v%s" % (PRODUCT, __version__))
        self.root.geometry("1180x780")
        self.root.minsize(960, 640)
        self.style = ttk.Style(self.root)
        try:
            self.style.theme_use("clam")
        except tk.TclError:
            pass
        self.was_busy = False
        self.loading = False
        self.capture = None
        self.map_layout = None
        self.log_shown = -1
        self.vars = {}
        self._build()
        self.apply_theme(app.store.config["Theme"])
        self.refresh_profiles()
        self.show_profile()
        self.show_settings()
        self.root.protocol("WM_DELETE_WINDOW", self.on_close)
        self.root.after(100, self.tick)
        app.store.log("Info", "Interfaz gráfica Tk abierta.")

    # ------------------------------------------------------------------ util
    def guard(self, fn, *a):
        try:
            return fn(*a)
        except Exception as exc:  # noqa: BLE001
            self.app.store.log("Error", str(exc))
            messagebox.showwarning("AutoClicker", str(exc), parent=self.root)
            return None

    def var(self, name, kind=tk.StringVar, value=""):
        v = kind(value=value)
        self.vars[name] = v
        return v

    def entry(self, parent, name, width=12):
        e = ttk.Entry(parent, textvariable=self.var(name), width=width)
        e.bind("<FocusOut>", lambda _e: self.autosave())
        e.bind("<Return>", lambda _e: self.autosave())
        return e

    # ------------------------------------------------------------------ UI
    def _build(self):
        r = self.root
        # Cabecera
        head = ttk.Frame(r, style="Panel.TFrame", padding=(16, 10))
        head.pack(side="top", fill="x")
        self.dot = tk.Canvas(head, width=18, height=18, highlightthickness=0)
        self.dot.pack(side="left", padx=(0, 10))
        self.dot_id = self.dot.create_oval(2, 2, 16, 16, fill="#6B7280", outline="")
        tb = ttk.Frame(head, style="Panel.TFrame")
        tb.pack(side="left")
        ttk.Label(tb, text="AutoClicker Secure Portable", style="Title.TLabel").pack(anchor="w")
        self.status_lbl = ttk.Label(tb, text="Inactivo", style="PanelMuted.TLabel")
        self.status_lbl.pack(anchor="w")
        ttk.Button(head, text="Tema claro/oscuro", command=lambda: self.guard(self.toggle_theme)).pack(side="right")
        self.profile_combo = ttk.Combobox(head, state="readonly", width=26)
        self.profile_combo.pack(side="right", padx=10)
        self.profile_combo.bind("<<ComboboxSelected>>", lambda _e: self.guard(self.on_profile_combo))
        ttk.Label(head, text="Perfil:", style="PanelMuted.TLabel").pack(side="right")

        # Pie
        foot = ttk.Frame(r, style="Panel.TFrame", padding=(16, 6))
        foot.pack(side="bottom", fill="x")
        self.footer_lbl = ttk.Label(foot, text="", style="PanelMuted.TLabel")
        self.footer_lbl.pack(side="left")
        self.cursor_lbl = ttk.Label(foot, text="Cursor: -", style="PanelMuted.TLabel")
        self.cursor_lbl.pack(side="right")

        body = ttk.Frame(r, padding=12)
        body.pack(fill="both", expand=True)
        left = ttk.Frame(body, width=330)
        left.pack(side="left", fill="y", padx=(0, 12))
        left.pack_propagate(False)
        self._build_control(left)
        self.nb = ttk.Notebook(body)
        self.nb.pack(side="left", fill="both", expand=True)
        self._build_execution()
        self._build_points()
        self._build_profiles()
        self._build_settings()
        self._build_log()

        l, t, rr, b = self.app.backend.virtual_bounds()
        self.footer_lbl.config(text="Escritorio virtual: X %d..%d · Y %d..%d · %s · Datos: %s" % (
            l, rr, t, b, self.app.backend_msg, self.app.store.data_dir))

    def _tile(self, parent, title, row, col):
        f = ttk.Frame(parent, style="Card.TFrame", padding=(12, 8))
        f.grid(row=row, column=col, sticky="nsew", padx=(0, 8 if col == 0 else 0), pady=(0, 8))
        ttk.Label(f, text=title, style="CardMuted.TLabel").pack(anchor="w")
        v = ttk.Label(f, text="0", style="Tile.TLabel")
        v.pack(anchor="w")
        return v

    def _build_control(self, p):
        st = ttk.Frame(p, style="Card.TFrame", padding=(12, 8))
        st.pack(fill="x", pady=(0, 8))
        ttk.Label(st, text="Estado del motor", style="CardMuted.TLabel").pack(anchor="w")
        self.state_lbl = ttk.Label(st, text="Inactivo", style="CardBig.TLabel")
        self.state_lbl.pack(anchor="w")
        self.reason_lbl = ttk.Label(st, text="", style="CardMuted.TLabel", wraplength=290)
        self.reason_lbl.pack(anchor="w")
        g = ttk.Frame(p)
        g.pack(fill="x")
        g.columnconfigure(0, weight=1)
        g.columnconfigure(1, weight=1)
        self.cycles_lbl = self._tile(g, "Ciclos", 0, 0)
        self.clicks_lbl = self._tile(g, "Clics", 0, 1)
        self.elapsed_lbl = self._tile(g, "Transcurrido", 1, 0)
        self.remaining_lbl = self._tile(g, "Restante", 1, 1)
        self.elapsed_lbl.config(text="00:00:00")
        self.remaining_lbl.config(text="-")
        info = ttk.Frame(p, style="Card.TFrame", padding=(12, 8))
        info.pack(fill="x", pady=(0, 8))
        self.info_lbls = {}
        for key, label in (("interval", "Intervalo"), ("point", "Punto actual"), ("next", "Siguiente acción en")):
            row = ttk.Frame(info, style="Card.TFrame")
            row.pack(fill="x", pady=1)
            ttk.Label(row, text=label, style="CardMuted.TLabel").pack(side="left")
            self.info_lbls[key] = ttk.Label(row, text="-", style="Card.TLabel")
            self.info_lbls[key].pack(side="right")
        self.progress = ttk.Progressbar(info, maximum=100)
        self.progress.pack(fill="x", pady=(6, 0))
        self.start_btn = tk.Button(p, text="▶  Iniciar", command=lambda: self.guard(self.start_run, False),
                                   font=("TkDefaultFont", 13, "bold"), fg="white", relief="flat", height=1, pady=8)
        self.start_btn.pack(fill="x", pady=(0, 8))
        self.pause_btn = tk.Button(p, text="❚❚  Pausar", command=lambda: self.guard(self.app.engine.toggle_pause),
                                   font=("TkDefaultFont", 13, "bold"), fg="white", relief="flat", height=1, pady=8, state="disabled")
        self.pause_btn.pack(fill="x", pady=(0, 8))
        self.stop_btn = tk.Button(p, text="■  Detener", command=lambda: self.guard(self.stop_run),
                                  font=("TkDefaultFont", 13, "bold"), fg="white", relief="flat", height=1, pady=8)
        self.stop_btn.pack(fill="x", pady=(0, 8))
        self.sim_btn = ttk.Button(p, text="Simular (sin clics)", command=lambda: self.guard(self.start_run, True))
        self.sim_btn.pack(fill="x", pady=(0, 8))
        self.hotkeys_lbl = ttk.Label(p, text="", style="Muted.TLabel", wraplength=320)
        self.hotkeys_lbl.pack(anchor="w")

    def _build_execution(self):
        f = ttk.Frame(self.nb, padding=12)
        self.nb.add(f, text="Ejecución")
        self.exec_frame = f
        c1 = ttk.Frame(f)
        c1.pack(side="left", fill="both", expand=True, padx=(0, 24))
        c2 = ttk.Frame(f)
        c2.pack(side="left", fill="both", expand=True)

        ttk.Label(c1, text="Intervalo entre clics", style="Section.TLabel").pack(anchor="w", pady=(0, 6))
        self.preset_combo = ttk.Combobox(c1, state="readonly", values=list(INTERVAL_PRESETS) + ["Personalizado"])
        self.preset_combo.pack(fill="x")
        self.preset_combo.bind("<<ComboboxSelected>>", lambda _e: (self.sync_preset(), self.autosave()))
        row = ttk.Frame(c1)
        row.pack(fill="x", pady=4)
        ce = self.entry(row, "interval_custom")
        ce.pack(side="left", fill="x", expand=True)
        ce.bind("<KeyRelease>", lambda _e: self.preset_combo.set("Personalizado"))
        self.unit_combo = ttk.Combobox(row, state="readonly", values=["s", "ms"], width=5)
        self.unit_combo.pack(side="left", padx=(6, 0))
        self.unit_combo.bind("<<ComboboxSelected>>", lambda _e: self.autosave())
        ttk.Label(c1, text="Punto o coma decimal. Mínimo 10 ms.", style="Muted.TLabel").pack(anchor="w")

        ttk.Label(c1, text="Programación de inicio", style="Section.TLabel").pack(anchor="w", pady=(12, 6))
        ttk.Checkbutton(c1, text="Iniciar inmediatamente (sin espera)", variable=self.var("immediate", tk.BooleanVar, False),
                        command=self.autosave).pack(anchor="w")
        self._labeled(c1, "Espera inicial (segundos)", "initial_delay")

        ttk.Label(c1, text="Tipo de clic", style="Section.TLabel").pack(anchor="w", pady=(12, 6))
        row = ttk.Frame(c1)
        row.pack(fill="x")
        ttk.Label(row, text="Botón del mouse").pack(side="left")
        self.button_combo = ttk.Combobox(row, state="readonly", values=[BUTTON_NAMES[b] for b in BUTTON_KEYS], width=14)
        self.button_combo.pack(side="right")
        self.button_combo.bind("<<ComboboxSelected>>", lambda _e: self.autosave())
        ttk.Checkbutton(c1, text="Doble clic", variable=self.var("double", tk.BooleanVar, False), command=self.autosave).pack(anchor="w", pady=4)
        self._labeled(c1, "Separación del doble clic (ms)", "gap")

        ttk.Label(c2, text="Límites (0 = sin límite)", style="Section.TLabel").pack(anchor="w", pady=(0, 6))
        for label, key in (("Cantidad de ciclos", "max_cycles"), ("Cantidad de clics", "max_clicks"),
                           ("Duración máxima (segundos)", "max_duration"), ("Pausa extra entre ciclos (ms)", "cycle_pause")):
            self._labeled(c2, label, key)
        ttk.Label(c2, text="Un ciclo = un recorrido por todos los puntos activos. La duración no cuenta pausas ni la espera inicial.",
                  style="Muted.TLabel", wraplength=380).pack(anchor="w", pady=4)
        ttk.Label(c2, text="Precisión temporal", style="Section.TLabel").pack(anchor="w", pady=(12, 6))
        self.timing_combo = ttk.Combobox(c2, state="readonly", values=["Intervalo tras clic", "Cadencia fija (compensada)"])
        self.timing_combo.pack(fill="x")
        self.timing_combo.bind("<<ComboboxSelected>>", lambda _e: self.autosave())
        ttk.Label(c2, text="Intervalo tras clic: el intervalo empieza al terminar el clic. Cadencia fija: compensa la duración del clic para no acumular retraso.",
                  style="Muted.TLabel", wraplength=380).pack(anchor="w", pady=4)
        self.validation_lbl = ttk.Label(c2, text="", style="Error.TLabel", wraplength=380)
        self.validation_lbl.pack(anchor="w", pady=(12, 0))
        self.saved_lbl = ttk.Label(c2, text="", style="Muted.TLabel")
        self.saved_lbl.pack(anchor="w")

    def sync_preset(self):
        """Muestra en el cuadro personalizado el valor del intervalo predefinido elegido."""
        sel = self.preset_combo.get()
        if sel in INTERVAL_PRESETS:
            ms = INTERVAL_PRESETS[sel]
            if ms >= 1000:
                self.unit_combo.set("s")
                self.vars["interval_custom"].set(("%.3f" % (ms / 1000.0)).rstrip("0").rstrip("."))
            else:
                self.unit_combo.set("ms")
                self.vars["interval_custom"].set(str(ms))

    def _labeled(self, parent, label, key):
        row = ttk.Frame(parent)
        row.pack(fill="x", pady=2)
        ttk.Label(row, text=label).pack(side="left")
        self.entry(row, key, 12).pack(side="right")

    def _build_points(self):
        f = ttk.Frame(self.nb, padding=12)
        self.nb.add(f, text="Puntos")
        top = ttk.Frame(f)
        top.pack(fill="both", expand=True)
        cols = ("order", "name", "x", "y", "enabled", "delay", "action")
        self.tree = ttk.Treeview(top, columns=cols, show="headings", selectmode="extended", height=8)
        for c, t, w in zip(cols, ("#", "Nombre", "X", "Y", "Activo", "Retardo", "Acción"), (40, 200, 70, 70, 60, 90, 170)):
            self.tree.heading(c, text=t)
            self.tree.column(c, width=w, anchor="w" if c == "name" else "center", stretch=(c == "name"))
        self.tree.pack(side="left", fill="both", expand=True, padx=(0, 10))
        self.tree.bind("<<TreeviewSelect>>", lambda _e: (self.show_point_editor(), self.draw_map()))
        ed = ttk.Frame(top, style="Card.TFrame", padding=10, width=250)
        ed.pack(side="left", fill="y")
        ttk.Label(ed, text="Punto seleccionado", style="CardSection.TLabel").pack(anchor="w", pady=(0, 4))
        # Comandos del punto como iconos; al pasar el ratón se muestra su nombre abajo del editor
        bar = ttk.Frame(ed, style="Card.TFrame")
        bar.pack(anchor="w", pady=(0, 6))
        self.point_buttons = []
        for icon, tip, fn in (("✔", "Guardar cambios del punto", self.apply_point), ("❐", "Duplicar", self.dup_point),
                              ("◐", "Activar / desactivar", self.toggle_point), ("▲", "Subir en el orden", lambda: self.move_point(-1)),
                              ("▼", "Bajar en el orden", lambda: self.move_point(1)), ("◎", "Probar posición (sin clic)", self.test_point)):
            b = ttk.Button(bar, text=icon, width=3, command=lambda fn=fn: self.guard(fn))
            b.pack(side="left", padx=(0, 3))
            b.bind("<Enter>", lambda _e, t=tip: self.pt_info.config(text=t))
            self.point_buttons.append(b)
        self.apply_pt_btn = self.point_buttons[0]
        for label, key in (("Nombre", "pt_name"), ("X", "pt_x"), ("Y", "pt_y"), ("Retardo propio (ms, vacío = perfil)", "pt_delay")):
            ttk.Label(ed, text=label, style="CardMuted.TLabel").pack(anchor="w")
            ttk.Entry(ed, textvariable=self.var(key), width=26).pack(fill="x", pady=(0, 4))
        ttk.Label(ed, text="Acción", style="CardMuted.TLabel").pack(anchor="w")
        ttk.Combobox(ed, textvariable=self.var("pt_action"), state="readonly", width=24,
                     values=("Clic", "Arrastre (pulsar, mover y soltar)")).pack(fill="x", pady=(0, 4))
        for label, key in (("Fin X (arrastre)", "pt_end_x"), ("Fin Y (arrastre)", "pt_end_y"), ("Duración del arrastre (ms)", "pt_swipe_ms")):
            ttk.Label(ed, text=label, style="CardMuted.TLabel").pack(anchor="w")
            ttk.Entry(ed, textvariable=self.var(key), width=26).pack(fill="x", pady=(0, 4))
        ttk.Checkbutton(ed, text="Activo", variable=self.var("pt_enabled", tk.BooleanVar, True)).pack(anchor="w")
        self.pt_info = ttk.Label(ed, text="", style="CardMuted.TLabel", wraplength=230)
        self.pt_info.pack(anchor="w")

        acts = ttk.Frame(f)
        acts.pack(fill="x", pady=8)
        def drop(text, items):
            mb = ttk.Menubutton(acts, text=text + " ▾")
            m = tk.Menu(mb, tearoff=0)
            for label, fn in items:
                m.add_command(label=label, command=lambda fn=fn: self.guard(fn))
            mb["menu"] = m
            return mb
        for n, w in enumerate((
                drop("Capturar", (("Capturar clic (clic o F9)", lambda: self.start_capture("click")),
                                  ("Capturar arrastre (inicio y fin)", lambda: self.start_capture("swipe")),
                                  ("Capturar macro (secuencia con tiempos; ESC termina)", lambda: self.start_capture("macro")))),
                ttk.Button(acts, text="Usar posición actual (en 3 s)", command=lambda: self.guard(lambda: self.start_capture("delay"))),
                drop("Agregar manual", (("Clic: X,Y", lambda: self.add_manual(False)), ("Arrastre: X1,Y1,X2,Y2", lambda: self.add_manual(True)))),
                drop("Eliminar", (("Eliminar punto actual", lambda: self.delete_points("current")),
                                  ("Eliminar puntos seleccionados", lambda: self.delete_points("selected")),
                                  ("Eliminar todos los puntos", lambda: self.delete_points("all")))))):
            w.grid(row=0, column=n, sticky="ew", padx=(0, 6), pady=(0, 6))
            acts.columnconfigure(n, weight=1, uniform="pts")
            self.point_buttons.append(w)

        mf = ttk.Frame(f, style="Card.TFrame", padding=6)
        mf.pack(fill="both", expand=False)
        hdr = ttk.Frame(mf, style="Card.TFrame")
        hdr.pack(fill="x")
        ttk.Label(hdr, text="Mapa del escritorio virtual (clic sobre un punto para seleccionarlo)", style="CardMuted.TLabel").pack(side="left")
        self.map_info = ttk.Label(hdr, text="", style="CardMuted.TLabel")
        self.map_info.pack(side="right")
        self.map = tk.Canvas(mf, height=220, highlightthickness=0)
        self.map.pack(fill="both", expand=True)
        self.map.bind("<Configure>", lambda _e: self.draw_map())
        self.map.bind("<Button-1>", self.on_map_click)

    def _build_profiles(self):
        f = ttk.Frame(self.nb, padding=12)
        self.nb.add(f, text="Perfiles")
        self.profiles_list = tk.Listbox(f, font=("TkDefaultFont", 12), activestyle="none", borderwidth=0, highlightthickness=1)
        self.profiles_list.pack(side="left", fill="both", expand=True, padx=(0, 10))
        self.profiles_list.bind("<<ListboxSelect>>", lambda _e: self.on_profile_select())
        side = ttk.Frame(f, width=300)
        side.pack(side="left", fill="y")
        ttk.Label(side, text="Nombre", style="Section.TLabel").pack(anchor="w")
        ttk.Entry(side, textvariable=self.var("profile_name"), width=32).pack(fill="x", pady=4)
        self.profile_buttons = []
        grid = ttk.Frame(side)
        grid.pack(fill="x")
        for i, (text, fn) in enumerate((("Activar", self.activate_profile), ("Crear", self.new_profile),
                                        ("Renombrar", self.rename_profile), ("Duplicar", self.dup_profile),
                                        ("Eliminar", self.delete_profile), ("Exportar JSON", self.export_profile),
                                        ("Importar JSON", self.import_profile))):
            b = ttk.Button(grid, text=text, command=lambda fn=fn: self.guard(fn))
            b.grid(row=i // 2, column=i % 2, sticky="ew", padx=(0, 6), pady=(0, 6))
            self.profile_buttons.append(b)
        ttk.Label(side, text="Los perfiles importados se validan antes de cargarse. Los puntos fuera de los monitores actuales se importan desactivados.",
                  style="Muted.TLabel", wraplength=290).pack(anchor="w", pady=6)
        ttk.Label(side, text="Detalle", style="Section.TLabel").pack(anchor="w")
        self.profile_detail = ttk.Label(side, text="", style="Muted.TLabel", wraplength=290, justify="left")
        self.profile_detail.pack(anchor="w")

    def _build_settings(self):
        f = ttk.Frame(self.nb, padding=12)
        self.nb.add(f, text="Configuración")
        c1 = ttk.Frame(f)
        c1.pack(side="left", fill="both", expand=True, padx=(0, 24))
        c2 = ttk.Frame(f)
        c2.pack(side="left", fill="both", expand=True)

        def combo(parent, label, key, values):
            row = ttk.Frame(parent)
            row.pack(fill="x", pady=2)
            ttk.Label(row, text=label).pack(side="left")
            cb = ttk.Combobox(row, state="readonly", values=values, width=14, textvariable=self.var(key))
            cb.pack(side="right")
            return cb

        def field(parent, label, key):
            row = ttk.Frame(parent)
            row.pack(fill="x", pady=2)
            ttk.Label(row, text=label).pack(side="left")
            ttk.Entry(row, textvariable=self.var(key), width=16).pack(side="right")

        ttk.Label(c1, text="Apariencia", style="Section.TLabel").pack(anchor="w", pady=(0, 6))
        combo(c1, "Tema", "s_theme", ["Oscuro", "Claro"])
        ttk.Label(c1, text="Atajos de teclado globales", style="Section.TLabel").pack(anchor="w", pady=(12, 6))
        combo(c1, "Detener", "s_stop", list(HOTKEY_NAMES))
        combo(c1, "Pausar / reanudar", "s_pause", list(HOTKEY_NAMES))
        combo(c1, "Parada de emergencia", "s_emergency", list(HOTKEY_NAMES))
        ttk.Label(c1, text="Valores predeterminados (perfiles nuevos)", style="Section.TLabel").pack(anchor="w", pady=(12, 6))
        field(c1, "Intervalo (segundos)", "s_interval")
        field(c1, "Espera inicial (segundos)", "s_delay")
        combo(c1, "Botón", "s_button", [BUTTON_NAMES[b] for b in BUTTON_KEYS])
        field(c1, "Separación doble clic (ms)", "s_gap")
        ttk.Checkbutton(c1, text="Doble clic por defecto", variable=self.var("s_double", tk.BooleanVar, False)).pack(anchor="w", pady=4)

        ttk.Label(c2, text="Seguridad", style="Section.TLabel").pack(anchor="w", pady=(0, 6))
        field(c2, "Tope de seguridad de ciclos", "s_safety")
        for text, key in (("Confirmar ejecución sin límites", "s_confirm"), ("Verificar posición antes de cada clic", "s_verify"),
                          ("Verificar integridad (SHA-256) al iniciar", "s_integrity")):
            ttk.Checkbutton(c2, text=text, variable=self.var(key, tk.BooleanVar, True)).pack(anchor="w", pady=2)
        combo(c2, "Nivel de registro", "s_loglevel", list(LOG_LEVELS))
        combo(c2, "Backend (al reiniciar)", "s_backend", ["auto", "x11", "ydotool", "macos"])
        ttk.Label(c2, text="Carpetas (relativas a la carpeta de datos o absolutas)", style="Section.TLabel").pack(anchor="w", pady=(12, 6))
        field(c2, "Perfiles", "s_profiles_dir")
        field(c2, "Registros", "s_logs_dir")
        row = ttk.Frame(c2)
        row.pack(fill="x", pady=8)
        self.settings_buttons = [
            ttk.Button(row, text="Guardar configuración", command=lambda: self.guard(self.save_settings)),
            ttk.Button(row, text="Restaurar predeterminados", command=lambda: self.guard(self.reset_settings))]
        for b in self.settings_buttons:
            b.pack(side="left", padx=(0, 6))
        self.settings_status = ttk.Label(c2, text="", style="Muted.TLabel", wraplength=380)
        self.settings_status.pack(anchor="w")
        ttk.Label(c2, text="Estadísticas e integridad", style="Section.TLabel").pack(anchor="w", pady=(12, 6))
        self.stats_lbl = ttk.Label(c2, text="", style="Muted.TLabel", wraplength=380)
        self.stats_lbl.pack(anchor="w")
        row = ttk.Frame(c2)
        row.pack(fill="x", pady=6)
        for text, fn in (("Exportar estadísticas CSV", self.export_stats), ("Verificar integridad", self.verify_integrity),
                         ("Abrir datos", lambda: self.open_folder(self.app.store.data_dir))):
            ttk.Button(row, text=text, command=lambda fn=fn: self.guard(fn)).pack(side="left", padx=(0, 6))
        self.sysinfo_lbl = ttk.Label(c2, text="", style="Muted.TLabel", wraplength=380)
        self.sysinfo_lbl.pack(anchor="w")

    def _build_log(self):
        f = ttk.Frame(self.nb, padding=12)
        self.nb.add(f, text="Registro")
        self.log_text = tk.Text(f, wrap="none", font=("TkFixedFont", 10), borderwidth=0, state="disabled")
        self.log_text.pack(fill="both", expand=True)
        row = ttk.Frame(f)
        row.pack(fill="x", pady=(8, 0))
        ttk.Button(row, text="Abrir carpeta de registros", command=lambda: self.guard(self.open_folder, self.app.store.logs_dir)).pack(side="left", padx=(0, 6))
        ttk.Button(row, text="Limpiar vista", command=self.clear_log).pack(side="left")

    # ------------------------------------------------------------------ tema
    def apply_theme(self, theme):
        c = PALETTES.get(theme, PALETTES["Dark"])
        self.colors = c
        s = self.style
        self.root.configure(bg=c["bg"])
        s.configure(".", background=c["bg"], foreground=c["fg"], fieldbackground=c["input"], bordercolor=c["line"],
                    lightcolor=c["line"], darkcolor=c["line"], troughcolor=c["input"], selectbackground=c["accent"],
                    selectforeground="#FFFFFF", insertcolor=c["fg"])
        s.configure("TFrame", background=c["bg"])
        s.configure("Panel.TFrame", background=c["panel"])
        s.configure("Card.TFrame", background=c["card"])
        s.configure("TLabel", background=c["bg"], foreground=c["fg"])
        s.configure("Muted.TLabel", background=c["bg"], foreground=c["muted"])
        s.configure("Error.TLabel", background=c["bg"], foreground=c["err"])
        s.configure("Section.TLabel", background=c["bg"], foreground=c["accent"], font=("TkDefaultFont", 11, "bold"))
        s.configure("Title.TLabel", background=c["panel"], foreground=c["fg"], font=("TkDefaultFont", 15, "bold"))
        s.configure("PanelMuted.TLabel", background=c["panel"], foreground=c["muted"])
        s.configure("Card.TLabel", background=c["card"], foreground=c["fg"], font=("TkDefaultFont", 10, "bold"))
        s.configure("CardMuted.TLabel", background=c["card"], foreground=c["muted"])
        s.configure("CardSection.TLabel", background=c["card"], foreground=c["accent"], font=("TkDefaultFont", 11, "bold"))
        s.configure("CardBig.TLabel", background=c["card"], foreground=c["fg"], font=("TkDefaultFont", 16, "bold"))
        s.configure("Tile.TLabel", background=c["card"], foreground=c["fg"], font=("TkDefaultFont", 18, "bold"))
        s.configure("TButton", background=c["card"], foreground=c["fg"], padding=(10, 5))
        s.map("TButton", background=[("active", c["input"]), ("disabled", c["bg"])], foreground=[("disabled", c["muted"])])
        s.configure("TCheckbutton", background=c["bg"], foreground=c["fg"])
        s.map("TCheckbutton", background=[("active", c["bg"])])
        s.configure("TNotebook", background=c["bg"], borderwidth=0)
        s.configure("TNotebook.Tab", background=c["bg"], foreground=c["fg"], padding=(16, 8))
        s.map("TNotebook.Tab", background=[("selected", c["card"])])
        s.configure("Treeview", background=c["panel"], fieldbackground=c["panel"], foreground=c["fg"], rowheight=24)
        s.configure("Treeview.Heading", background=c["card"], foreground=c["muted"])
        s.configure("TEntry", fieldbackground=c["input"], foreground=c["fg"])
        s.configure("TCombobox", fieldbackground=c["input"], foreground=c["fg"], background=c["card"], arrowcolor=c["fg"])
        s.map("TCombobox", fieldbackground=[("readonly", c["input"]), ("disabled", c["bg"])],
              foreground=[("readonly", c["fg"]), ("disabled", c["muted"])], selectbackground=[("readonly", c["input"])],
              selectforeground=[("readonly", c["fg"])])
        s.configure("Horizontal.TProgressbar", background=c["accent"], troughcolor=c["input"])
        self.root.option_add("*TCombobox*Listbox.background", c["input"])
        self.root.option_add("*TCombobox*Listbox.foreground", c["fg"])
        self.dot.configure(bg=c["panel"])
        self.start_btn.configure(bg=c["ok"], activebackground=c["ok"])
        self.pause_btn.configure(bg=c["warn"], activebackground=c["warn"])
        self.stop_btn.configure(bg=c["err"], activebackground=c["err"])
        self.profiles_list.configure(bg=c["panel"], fg=c["fg"], selectbackground=c["accent"], highlightbackground=c["line"])
        self.log_text.configure(bg=c["panel"], fg=c["fg"], insertbackground=c["fg"])
        self.map.configure(bg=c["card"])
        self.draw_map()

    def toggle_theme(self):
        cfg = self.app.store.config
        cfg["Theme"] = "Light" if cfg["Theme"] == "Dark" else "Dark"
        self.app.store.save_config()
        self.apply_theme(cfg["Theme"])
        self.show_settings()

    # ------------------------------------------------------------- perfiles
    def refresh_profiles(self):
        lst = self.app.store.list_profiles()
        self.profile_combo["values"] = [p["Name"] for p in lst]
        self.profile_combo.set(self.app.profile.name)
        self.profiles_list.delete(0, "end")
        self._profile_names = []
        for p in lst:
            self.profiles_list.insert("end", "%s  (%d puntos)%s" % (p["Name"], p["Points"], "" if p["Valid"] else "  [inválido]"))
            self._profile_names.append(p["Name"])

    def selected_profile(self):
        sel = self.profiles_list.curselection()
        return self._profile_names[sel[0]] if sel else None

    def on_profile_combo(self):
        name = self.profile_combo.get()
        if name and name != self.app.profile.name:
            self.app.select_profile(name)
            self.show_profile()
            self.refresh_profiles()

    def on_profile_select(self):
        n = self.selected_profile()
        if n:
            self.vars["profile_name"].set(n)
        self.show_profile_detail()

    def show_profile_detail(self):
        name = self.selected_profile() or self.app.profile.name
        try:
            p = self.app.store.load_profile(name)
            self.profile_detail.config(text="%s\nIntervalo: %s · Espera: %s\nBotón: %s · %s\nPuntos: %d activos de %d\nCiclos: %s · Duración: %s\nModificado (UTC): %s" % (
                p.name, format_interval(p.interval_ms), format_interval(p.initial_delay_ms), BUTTON_NAMES[p.button],
                "doble clic" if p.double_click else "clic sencillo", sum(1 for x in p.points if x.enabled), len(p.points),
                p.max_cycles or "sin límite", format_duration(p.max_duration_sec) if p.max_duration_sec else "sin límite", p.modified_utc))
        except Exception as exc:  # noqa: BLE001
            self.profile_detail.config(text="No se pudo leer el perfil: %s" % exc)

    def activate_profile(self):
        n = self.selected_profile()
        if not n:
            raise ValueError("Seleccione un perfil.")
        self.app.select_profile(n)
        self.refresh_profiles()
        self.show_profile()

    def new_profile(self):
        name = self.vars["profile_name"].get().strip()
        if not name or self.app.store.exists(name):
            name = simpledialog.askstring("Nuevo perfil", "Nombre del nuevo perfil:", parent=self.root,
                                          initialvalue=self.app.store.unique_name("Nuevo perfil"))
        if not name:
            return
        self.app.store.create_profile(name)
        self.app.select_profile(name)
        self.refresh_profiles()
        self.show_profile()

    def rename_profile(self):
        old = self.selected_profile()
        if not old:
            raise ValueError("Seleccione un perfil.")
        new = self.vars["profile_name"].get().strip()
        if not new or new == old:
            new = simpledialog.askstring("Renombrar", "Nuevo nombre para '%s':" % old, parent=self.root, initialvalue=old)
        if not new or new == old:
            return
        was = self.app.profile.name.lower() == old.lower()
        r = self.app.store.rename_profile(old, new)
        if was:
            self.app.select_profile(r.name)
        self.refresh_profiles()
        self.show_profile()

    def dup_profile(self):
        n = self.selected_profile()
        if not n:
            raise ValueError("Seleccione un perfil.")
        self.app.store.duplicate_profile(n)
        self.refresh_profiles()

    def delete_profile(self):
        n = self.selected_profile()
        if not n:
            raise ValueError("Seleccione un perfil.")
        if not messagebox.askyesno("Confirmar", "¿Eliminar el perfil '%s' y su archivo JSON?" % n, parent=self.root):
            return
        was = self.app.profile.name.lower() == n.lower()
        self.app.store.delete_profile(n)
        if was:
            self.app.profile = self.app.store.ensure_profiles()
        self.refresh_profiles()
        self.show_profile()

    def export_profile(self):
        n = self.selected_profile() or self.app.profile.name
        path = filedialog.asksaveasfilename(parent=self.root, defaultextension=".json", initialfile=file_slug(n),
                                            filetypes=[("Perfil JSON", "*.json")])
        if path:
            self.app.store.export_profile(n, path)
            self.profile_detail.config(text="Exportado: %s" % path)

    def import_profile(self):
        path = filedialog.askopenfilename(parent=self.root, filetypes=[("Perfil JSON", "*.json")])
        if path:
            p, dis = self.app.store.import_profile(path)
            self.refresh_profiles()
            messagebox.showinfo("Importar", "Perfil importado: %s\nPuntos desactivados por estar fuera de los monitores: %d" % (p.name, dis), parent=self.root)

    # ------------------------------------------------------------- ejecución
    def show_profile(self):
        self.loading = True
        try:
            p = self.app.profile
            self.preset_combo.set(preset_name(p.interval_ms))
            if p.interval_ms >= 1000:
                self.unit_combo.set("s")
                self.vars["interval_custom"].set(("%.3f" % (p.interval_ms / 1000.0)).rstrip("0").rstrip("."))
            else:
                self.unit_combo.set("ms")
                self.vars["interval_custom"].set(str(p.interval_ms))
            self.vars["immediate"].set(p.start_mode == "Immediate")
            self.vars["initial_delay"].set(("%.3f" % (p.initial_delay_ms / 1000.0)).rstrip("0").rstrip("."))
            self.button_combo.set(BUTTON_NAMES[p.button])
            self.vars["double"].set(p.double_click)
            self.vars["gap"].set(str(p.double_click_gap_ms))
            self.vars["max_cycles"].set(str(p.max_cycles))
            self.vars["max_clicks"].set(str(p.max_clicks))
            self.vars["max_duration"].set(str(p.max_duration_sec))
            self.vars["cycle_pause"].set(str(p.cycle_pause_ms))
            self.timing_combo.current(1 if p.timing_mode == "FixedRate" else 0)
            self.info_lbls["interval"].config(text=format_interval(p.interval_ms))
            self.validation_lbl.config(text="")
            self.refresh_points()
            self.show_profile_detail()
        finally:
            self.loading = False

    def read_profile_from_ui(self):
        v = self.vars
        errors = []
        preset = self.preset_combo.get()
        if preset and preset != "Personalizado":
            interval = INTERVAL_PRESETS[preset]
        else:
            interval = parse_interval_ms(v["interval_custom"].get(), self.unit_combo.get() or "s")
        if interval is None:
            errors.append("Intervalo inválido (mínimo 10 ms; use punto o coma decimal).")
        delay_txt = v["initial_delay"].get()
        delay = 0 if not delay_txt.strip() else parse_interval_ms(delay_txt, "s", 0, 3_600_000)
        if delay is None:
            errors.append("Espera inicial inválida (0 a 3600 s).")
        nums = {}
        for key, lo, hi, label in (("gap", 0, 2000, "Separación de doble clic"), ("max_cycles", 0, 1_000_000_000, "Ciclos"),
                                   ("max_clicks", 0, 1_000_000_000, "Clics"), ("max_duration", 0, 604800, "Duración"),
                                   ("cycle_pause", 0, 86_400_000, "Pausa entre ciclos")):
            txt = v[key].get().strip() or "0"
            try:
                n = int(txt)
                if not lo <= n <= hi:
                    raise ValueError
                nums[key] = n
            except ValueError:
                errors.append("%s: valor entero entre %d y %d." % (label, lo, hi))
        if not errors:
            p = self.app.profile
            p.interval_ms, p.initial_delay_ms = interval, delay
            p.start_mode = "Immediate" if v["immediate"].get() else "Delayed"
            names = [BUTTON_NAMES[b] for b in BUTTON_KEYS]
            p.button = BUTTON_KEYS[names.index(self.button_combo.get())] if self.button_combo.get() in names else "Left"
            p.double_click = bool(v["double"].get())
            p.double_click_gap_ms = nums["gap"]
            p.max_cycles, p.max_clicks = nums["max_cycles"], nums["max_clicks"]
            p.max_duration_sec, p.cycle_pause_ms = nums["max_duration"], nums["cycle_pause"]
            p.timing_mode = "FixedRate" if self.timing_combo.current() == 1 else "AfterClick"
            self.info_lbls["interval"].config(text=format_interval(p.interval_ms))
        self.validation_lbl.config(text="\n".join(errors))
        return errors

    def autosave(self):
        if self.loading:
            return
        if not self.read_profile_from_ui() and self.app.store.config.get("AutoSave", True):
            self.guard(self.app.save_profile)
            self.saved_lbl.config(text="Guardado automáticamente " + time.strftime("%H:%M:%S"))

    def set_editing(self, enabled):
        state = "normal" if enabled else "disabled"
        for w in [self.sim_btn, self.apply_pt_btn] + self.point_buttons + self.profile_buttons + self.settings_buttons:
            w.configure(state=state)
        self.start_btn.configure(state=state)
        self.profile_combo.configure(state="readonly" if enabled else "disabled")
        self.pause_btn.configure(state="disabled" if enabled else "normal")
        for child in self.exec_frame.winfo_children():
            self._set_state_recursive(child, state)
        self.stop_btn.configure(state="normal")  # siempre accesible

    def _set_state_recursive(self, w, state):
        try:
            if isinstance(w, ttk.Combobox):
                w.configure(state="readonly" if state == "normal" else "disabled")
            elif isinstance(w, (ttk.Entry, ttk.Checkbutton)):
                w.configure(state=state)
        except tk.TclError:
            pass
        for c in w.winfo_children():
            self._set_state_recursive(c, state)

    def start_run(self, dry_run):
        if self.read_profile_from_ui():
            raise ValueError("Corrija los valores marcados en la pestaña Ejecución.")
        self.app.save_profile()
        plan = self.app.make_plan(dry_run=dry_run)
        errors = self.app.engine.validate(plan)
        if errors:
            raise ValueError("\n".join(errors))
        cfg = self.app.store.config
        if plan.is_infinite() and cfg["ConfirmInfinite"]:
            if not messagebox.askyesno("Ejecución infinita", "Ejecución continua sin límite de ciclos, clics ni duración.\n\nTope de seguridad: %d ciclos.\nPuede detenerla con %s o %s.\n\n¿Continuar?" % (
                    cfg["SafetyMaxCycles"], cfg["Hotkeys"]["Stop"], cfg["Hotkeys"]["Emergency"]), parent=self.root):
                return
        self.app.start(plan, "GUI")
        self.was_busy = True
        self.set_editing(False)
        self.reason_lbl.config(text="Simulación: el cursor se mueve, sin clics." if dry_run else "")

    def stop_run(self):
        self.app.engine.stop("Detenido desde la ventana")
        self.app.backend.release_all()

    # ---------------------------------------------------------------- puntos
    def refresh_points(self, select_id=None):
        if select_id is None:
            sel = self.tree.selection()
            select_id = sel[0] if sel else None
        self.tree.delete(*self.tree.get_children())
        for p in self.app.profile.points:
            self.tree.insert("", "end", iid=p.id, values=(p.order, p.name, p.x, p.y, "Sí" if p.enabled else "No",
                                                         "(perfil)" if p.delay_ms < 0 else "%d ms" % p.delay_ms,
                                                         p.action_text()),
                             tags=("off",) if not p.enabled else ())
        self.tree.tag_configure("off", foreground=self.colors["muted"] if hasattr(self, "colors") else "gray")
        if select_id and self.tree.exists(select_id):
            self.tree.selection_set(select_id)
            self.tree.see(select_id)
        self.show_point_editor()
        self.draw_map()

    def selected_point(self):
        sel = self.tree.selection()
        if not sel:
            return None
        i = self.app.profile.find(sel[0])
        return self.app.profile.points[i] if i >= 0 else None

    def show_point_editor(self):
        p = self.selected_point()
        v = self.vars
        if p is None:
            for k in ("pt_name", "pt_x", "pt_y", "pt_delay", "pt_action", "pt_end_x", "pt_end_y", "pt_swipe_ms"):
                v[k].set("")
            self.pt_info.config(text="Seleccione un punto de la lista o del mapa.")
            return
        v["pt_name"].set(p.name)
        v["pt_x"].set(str(p.x))
        v["pt_y"].set(str(p.y))
        v["pt_delay"].set("" if p.delay_ms < 0 else str(p.delay_ms))
        v["pt_enabled"].set(p.enabled)
        v["pt_action"].set("Arrastre (pulsar, mover y soltar)" if p.is_swipe else "Clic")
        v["pt_end_x"].set(str(p.end_x if p.is_swipe else p.x + 200))
        v["pt_end_y"].set(str(p.end_y if p.is_swipe else p.y))
        v["pt_swipe_ms"].set(str(p.swipe_ms))
        self.pt_info.config(text="Ubicación: " + self.app.monitor_label(p.x, p.y))

    def need_point(self):
        p = self.selected_point()
        if p is None:
            raise ValueError("Seleccione un punto.")
        return p

    def apply_point(self):
        p = self.need_point()
        v = self.vars
        try:
            x, y = int(v["pt_x"].get()), int(v["pt_y"].get())
        except ValueError:
            raise ValueError("X e Y deben ser enteros.")
        d = v["pt_delay"].get().strip()
        delay = -1
        if d:
            try:
                delay = int(d)
                if delay < 0:
                    raise ValueError
            except ValueError:
                raise ValueError("Retardo: entero en ms (vacío = usar intervalo del perfil).")
        swipe = v["pt_action"].get().startswith("Arrastre")
        kw = {"action": "Swipe" if swipe else "Click"}
        if swipe:
            try:
                kw.update(end_x=int(v["pt_end_x"].get()), end_y=int(v["pt_end_y"].get()), swipe_ms=int(v["pt_swipe_ms"].get()))
            except ValueError:
                raise ValueError("Fin X, Fin Y y duración del arrastre deben ser enteros.")
        self.app.edit_point(p.id, name=v["pt_name"].get(), x=x, y=y, enabled=bool(v["pt_enabled"].get()), delay_ms=delay, **kw)
        self.refresh_points(p.id)

    def add_manual(self, swipe=False):
        import re
        l, t, r, b = self.app.backend.virtual_bounds()
        rng = "escritorio virtual X %d..%d, Y %d..%d" % (l, r, t, b)
        if swipe:
            txt = simpledialog.askstring("Agregar arrastre manual", "Arrastre X1,Y1,X2,Y2 (%s). Ejemplo: 100,500,900,500" % rng, parent=self.root)
            if not txt:
                return
            n = [int(v) for v in re.findall(r"-?\d+", txt)]
            if len(n) != 4:
                raise ValueError("Formato esperado: X1,Y1,X2,Y2 (cuatro números enteros).")
            pt = self.app.add_point(n[0], n[1])
            self.app.edit_point(pt.id, action="Swipe", end_x=n[2], end_y=n[3], swipe_ms=300)
            self.refresh_points(pt.id)
            self.refresh_profiles()
            return
        txt = simpledialog.askstring("Agregar punto manual", "Coordenadas X,Y (%s). Ejemplo: 300,200" % rng, parent=self.root)
        if not txt:
            return
        m = re.match(r"^\s*(-?\d+)\s*[,;\s]\s*(-?\d+)\s*$", txt)
        if not m:
            raise ValueError("Formato esperado: X,Y (números enteros).")
        pt = self.app.add_point(int(m.group(1)), int(m.group(2)))
        self.refresh_points(pt.id)
        self.refresh_profiles()

    def dup_point(self):
        c = self.app.duplicate_point(self.need_point().id)
        self.refresh_points(c.id)

    def toggle_point(self):
        p = self.need_point()
        self.app.edit_point(p.id, enabled=not p.enabled)
        self.refresh_points(p.id)

    def move_point(self, d):
        p = self.need_point()
        if self.app.move_point(p.id, d):
            self.refresh_points(p.id)

    def test_point(self):
        p = self.need_point()
        ok = self.app.test_point(p.x, p.y)
        self.pt_info.config(text="Cursor movido a (%d,%d) sin clic. Verificado: %s" % (p.x, p.y, ok))

    def delete_points(self, which):
        """which: current (punto del editor), selected (todos los seleccionados en la lista) o all."""
        if which == "current":
            ids = [self.need_point().id]
        elif which == "selected":
            ids = list(self.tree.selection())
            if not ids:
                raise ValueError("Seleccione uno o más puntos (Ctrl o Mayús + clic).")
        else:
            ids = [p.id for p in self.app.profile.points]
            if not ids:
                return
        names = ", ".join(p.name for p in self.app.profile.points if p.id in ids)
        msg = "¿Eliminar TODOS los puntos (%d) del perfil?" % len(ids) if which == "all" else "¿Eliminar %d punto(s): %s?" % (len(ids), names)
        if messagebox.askyesno("Confirmar", msg, parent=self.root):
            self.app.remove_points(ids)
            self.refresh_points()
            self.refresh_profiles()

    def start_capture(self, kind):
        if not self.app.backend.can_read_position:
            raise RuntimeError("Este backend no puede leer la posición del cursor (Wayland). Use 'Agregar manual'.")
        self.capture = {"kind": kind, "stage": "release", "t0": time.monotonic(), "pos": None}
        if kind in ("swipe", "macro"):
            self.capture["rec"] = MacroRecorder(self.app.backend, max_actions=2 if kind == "swipe" else 0)
            self.app.store.log("Info", "Captura de macro: haga clics y arrastres; F9 = posición sin clic; ESC termina." if kind == "macro"
                               else "Captura de arrastre: arrastre del inicio al fin, o clic/F9 en el inicio y en el fin. ESC cancela.")
            self.root.iconify()
        elif kind == "click":
            self.root.iconify()
        else:
            self.status_lbl.config(text="Coloque el cursor: se tomará la posición en 3 segundos...")
        self.root.after(20, self.step_capture)

    def step_capture(self):
        cap = self.capture
        if cap is None:
            return
        if "rec" in cap:
            self.step_recorder(cap)
            return
        b = self.app.backend
        el = time.monotonic() - cap["t0"]

        def finish(pos):
            self.capture = None
            self.root.deiconify()
            self.root.lift()
            if pos is not None:
                if b.on_any_monitor(*pos):
                    pt = self.guard(self.app.add_point, pos[0], pos[1])
                    if pt:
                        self.refresh_points(pt.id)
                        self.refresh_profiles()
                else:
                    messagebox.showwarning("Captura", "La posición está fuera de los monitores.", parent=self.root)
        if cap["kind"] == "delay":
            if el >= 3:
                finish(b.position())
            else:
                self.root.after(50, self.step_capture)
            return
        if el > 60 or b.is_key_down("Escape"):
            finish(None)
            return
        down = b.is_button_down("Left") or b.is_key_down("F9")
        if cap["stage"] == "release" and not down and el > 0.3:
            cap["stage"] = "armed"
        elif cap["stage"] == "armed" and down:
            cap["pos"], cap["stage"] = b.position(), "up"
        elif cap["stage"] == "up" and not down:
            finish(cap["pos"])
            return
        self.root.after(20, self.step_capture)

    def step_recorder(self, cap):
        """Arrastre (1 arrastre o 2 pulsaciones) y macro (secuencia hasta ESC) con MacroRecorder."""
        rec = cap["rec"]
        done = rec.step()
        ev = rec.events
        if cap["kind"] == "swipe" and ev and (abs(ev[0][3] - ev[0][0]) > 10 or abs(ev[0][4] - ev[0][1]) > 10):
            ev, done = ev[:1], True                                            # arrastre real
        if not done:
            self.root.after(15, self.step_recorder, cap)
            return
        self.capture = None
        self.root.deiconify()
        self.root.lift()
        if cap["kind"] == "swipe":
            if len(ev) == 2:                                                   # dos pulsaciones: inicio y fin
                ev = [(ev[0][0], ev[0][1], 0.0, ev[1][0], ev[1][1], 0.3)]
            if len(ev) != 1 or (abs(ev[0][3] - ev[0][0]) <= 10 and abs(ev[0][4] - ev[0][1]) <= 10):
                self.app.store.log("Info", "Captura de arrastre cancelada.")
                return
        pts = macro_to_points(ev)
        if not pts:
            self.app.store.log("Info", "Captura sin acciones.")
            return
        if cap["kind"] == "swipe":
            pts[0].delay_ms = -1
        self.guard(self.app.add_points, pts)
        self.refresh_points(pts[-1].id)
        self.refresh_profiles()

    # ------------------------------------------------------------------ mapa
    def draw_map(self):
        if not hasattr(self, "map"):
            return
        c = self.map
        c.delete("all")
        col = getattr(self, "colors", PALETTES["Dark"])
        w, h = c.winfo_width(), c.winfo_height()
        mons = self.app.backend.monitors()
        if w < 30 or h < 30 or not mons:
            self.map_layout = None
            return
        l, t, r, b = self.app.backend.virtual_bounds()
        vw, vh = r - l + 1, b - t + 1
        m = 10
        scale = min((w - 2 * m) / float(vw), (h - 2 * m) / float(vh))
        ox = m + ((w - 2 * m) - vw * scale) / 2
        oy = m + ((h - 2 * m) - vh * scale) / 2
        self.map_layout = (scale, ox, oy, l, t)
        for mon in mons:
            x0, y0 = ox + (mon.x - l) * scale, oy + (mon.y - t) * scale
            c.create_rectangle(x0, y0, x0 + mon.width * scale, y0 + mon.height * scale,
                               fill=col["panel"] if mon.primary else col["input"], outline=col["line"], width=2)
            c.create_text(x0 + 4, y0 + 2, anchor="nw", fill=col["muted"], font=("TkDefaultFont", 8),
                          text="%d%s  %dx%d  %d%%  (%d,%d)" % (mon.index, " principal" if mon.primary else "", mon.width,
                                                             mon.height, round(mon.scale * 100), mon.x, mon.y))
        sel = self.selected_point()
        for p in self.app.profile.points:
            x, y = ox + (p.x - l) * scale, oy + (p.y - t) * scale
            is_sel = sel is not None and sel.id == p.id
            r_ = 7 if is_sel else 5
            fill = col["idle"] if not p.enabled else (col["accent"] if is_sel else col["ok"])
            c.create_oval(x - r_, y - r_, x + r_, y + r_, fill=fill, outline=col["fg"])
            c.create_text(x + 8, y - 8, anchor="w", fill=col["fg"], text=str(p.order), font=("TkDefaultFont", 9))
        self.cursor_marker = c.create_oval(0, 0, 6, 6, fill=col["warn"], outline="")
        self.map_info.config(text="X %d..%d · Y %d..%d · %d monitor(es)" % (l, r, t, b, len(mons)))

    def on_map_click(self, ev):
        if not self.map_layout:
            return
        scale, ox, oy, l, t = self.map_layout
        best, bd = None, 1e18
        for p in self.app.profile.points:
            x, y = ox + (p.x - l) * scale, oy + (p.y - t) * scale
            d = (x - ev.x) ** 2 + (y - ev.y) ** 2
            if d < bd:
                best, bd = p, d
        if best is not None and bd <= 15 ** 2:
            self.tree.selection_set(best.id)
            self.tree.see(best.id)

    # ---------------------------------------------------------- configuración
    def show_settings(self):
        c = self.app.store.config
        d, hk, v = c["Defaults"], c["Hotkeys"], self.vars
        v["s_theme"].set("Claro" if c["Theme"] == "Light" else "Oscuro")
        v["s_stop"].set(hk["Stop"])
        v["s_pause"].set(hk["Pause"])
        v["s_emergency"].set(hk["Emergency"])
        v["s_interval"].set(("%.3f" % (d["IntervalMs"] / 1000.0)).rstrip("0").rstrip("."))
        v["s_delay"].set(("%.3f" % (d["InitialDelayMs"] / 1000.0)).rstrip("0").rstrip(".") or "0")
        v["s_button"].set(BUTTON_NAMES[d["Button"]])
        v["s_gap"].set(str(d["DoubleClickGapMs"]))
        v["s_double"].set(d["DoubleClick"])
        v["s_safety"].set(str(c["SafetyMaxCycles"]))
        v["s_confirm"].set(c["ConfirmInfinite"])
        v["s_verify"].set(c["VerifyPosition"])
        v["s_integrity"].set(c["VerifyIntegrityOnStart"])
        v["s_loglevel"].set(c["LogLevel"])
        v["s_backend"].set(c["Backend"])
        v["s_profiles_dir"].set(c["ProfilesDir"])
        v["s_logs_dir"].set(c["LogsDir"])
        keys_ok = self.app.backend.can_poll_keys
        self.hotkeys_lbl.config(text=("%s detener · %s pausar/reanudar · %s emergencia (funcionan aunque la ventana no tenga el foco)" % (
            hk["Stop"], hk["Pause"], hk["Emergency"])) if keys_ok else "Atajos globales no disponibles con este backend (Wayland): use los botones.")
        self.pause_btn.config(text="❚❚  Pausar (%s)" % hk["Pause"])
        self.stop_btn.config(text="■  Detener (%s)" % hk["Stop"])
        s = self.app.store.stats_summary()
        self.stats_lbl.config(text="Sesiones: %d · Ciclos: %d · Clics: %d · Tiempo activo: %s" % (
            s["Sessions"], s["TotalCycles"], s["TotalClicks"], format_duration(s["TotalSeconds"])))
        integ = self.app.verify_integrity()
        import platform
        self.sysinfo_lbl.config(text="Python %s · %s %s · Backend: %s · Integridad: %s (%d archivos) · Sin conexiones de red." % (
            platform.python_version(), platform.system(), platform.machine(), self.app.backend_msg, integ["Status"], integ["Checked"]))

    def save_settings(self):
        v, c = self.vars, self.app.store.config
        errors = []
        iv = parse_interval_ms(v["s_interval"].get(), "s")
        if iv is None:
            errors.append("Intervalo predeterminado inválido.")
        dl = parse_interval_ms(v["s_delay"].get() or "0", "s", 0, 3_600_000)
        if dl is None:
            errors.append("Espera predeterminada inválida.")
        try:
            gap = int(v["s_gap"].get())
            assert 0 <= gap <= 2000
        except (ValueError, AssertionError):
            errors.append("Separación de doble clic: 0 a 2000 ms.")
            gap = 80
        try:
            safety = int(v["s_safety"].get())
            assert safety >= 1
        except (ValueError, AssertionError):
            errors.append("Tope de ciclos: entero mayor que 0.")
            safety = 1
        keys = [v["s_stop"].get(), v["s_pause"].get(), v["s_emergency"].get()]
        if len(set(keys)) < 3 or not all(keys):
            errors.append("Las tres teclas de acceso rápido deben ser distintas.")
        for dkey in ("s_profiles_dir", "s_logs_dir"):
            if not v[dkey].get().strip():
                errors.append("Carpeta inválida.")
        if errors:
            self.settings_status.config(text=" ".join(errors))
            return
        names = [BUTTON_NAMES[b] for b in BUTTON_KEYS]
        c["Theme"] = "Light" if v["s_theme"].get() == "Claro" else "Dark"
        c["Hotkeys"].update({"Stop": keys[0], "Pause": keys[1], "Emergency": keys[2]})
        c["Defaults"].update({"IntervalMs": iv, "InitialDelayMs": dl, "DoubleClickGapMs": gap,
                              "Button": BUTTON_KEYS[names.index(v["s_button"].get())] if v["s_button"].get() in names else "Left",
                              "DoubleClick": bool(v["s_double"].get())})
        c["SafetyMaxCycles"] = safety
        c["ConfirmInfinite"] = bool(v["s_confirm"].get())
        c["VerifyPosition"] = bool(v["s_verify"].get())
        c["VerifyIntegrityOnStart"] = bool(v["s_integrity"].get())
        c["LogLevel"] = v["s_loglevel"].get() or "Info"
        c["Backend"] = v["s_backend"].get() or "auto"
        dirs_changed = (c["ProfilesDir"] != v["s_profiles_dir"].get().strip() or c["LogsDir"] != v["s_logs_dir"].get().strip())
        c["ProfilesDir"], c["LogsDir"] = v["s_profiles_dir"].get().strip(), v["s_logs_dir"].get().strip()
        self.app.store.save_config()
        if dirs_changed:
            self.app.store.apply_dirs()
            self.app.profile = self.app.store.ensure_profiles()
            self.refresh_profiles()
            self.show_profile()
        self.apply_theme(c["Theme"])
        self.show_settings()
        self.settings_status.config(text="Configuración guardada " + time.strftime("%H:%M:%S"))

    def reset_settings(self):
        if messagebox.askyesno("Confirmar", "¿Restaurar la configuración general a los valores predeterminados? Los perfiles no se borran.", parent=self.root):
            self.app.store.reset_config()
            self.apply_theme(self.app.store.config["Theme"])
            self.show_settings()
            self.app.profile = self.app.store.ensure_profiles()
            self.refresh_profiles()
            self.show_profile()

    def export_stats(self):
        path = filedialog.asksaveasfilename(parent=self.root, defaultextension=".csv",
                                            initialfile="estadisticas-%s.csv" % time.strftime("%Y%m%d-%H%M"),
                                            filetypes=[("CSV", "*.csv")])
        if path:
            self.app.store.export_stats(path)
            self.settings_status.config(text="Exportado: %s" % path)

    def verify_integrity(self):
        r = self.app.verify_integrity()
        if r["Status"] == "Ok":
            msg = "Integridad correcta: %d archivos verificados con SHA-256." % r["Checked"]
        elif r["Status"] == "NoManifest":
            msg = "No hay manifiesto integrity.sha256 (copia de desarrollo). Genérelo con Security/integrity/manifest.py."
        else:
            msg = "Archivos alterados o faltantes:\n" + "\n".join(r["Failures"])
        messagebox.showinfo("Integridad", msg, parent=self.root)

    @staticmethod
    def open_folder(path):
        opener = "open" if sys.platform == "darwin" else "xdg-open"
        subprocess.Popen([opener, path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def clear_log(self):
        self.app.store.log_buffer.clear()
        self.log_shown = -1

    # ------------------------------------------------------------------ bucle
    def tick(self):
        try:
            self.update_status()
        except Exception as exc:  # noqa: BLE001
            self.app.store.log("Error", "UI: %s" % exc)
        self.root.after(100, self.tick)

    def update_status(self):
        app = self.app
        app.pump_events()
        s = app.snapshot()
        col = self.colors
        self.dot.itemconfig(self.dot_id, fill={"Running": col["ok"], "Waiting": col["accent"], "Paused": col["warn"],
                                               "Error": col["err"]}.get(s["State"], col["idle"]))
        if s["Busy"]:
            self.state_lbl.config(text=s["StateText"])
            self.status_lbl.config(text="MOTOR ACTIVO · %s · perfil %s" % (s["StateText"], app.profile.name))
            self.cycles_lbl.config(text=str(s["Cycles"]))
            self.clicks_lbl.config(text=str(s["Clicks"]))
            self.elapsed_lbl.config(text=s["Elapsed"])
            self.remaining_lbl.config(text=s["Remaining"])
            self.info_lbls["point"].config(text=s["CurrentPoint"] or "-")
            self.info_lbls["next"].config(text="%.2f s (%s)" % (s["RemainingMs"] / 1000.0, s["Phase"]))
            self.progress["value"] = 100.0 * (1 - s["RemainingMs"] / s["PhaseTotalMs"]) if s["PhaseTotalMs"] > 0 else 0
            hk = app.store.config["Hotkeys"]["Pause"]
            self.pause_btn.config(text=("▶  Reanudar (%s)" if s["Paused"] else "❚❚  Pausar (%s)") % hk)
        elif self.was_busy:
            self.was_busy = False
            app.complete_session()
            self.set_editing(True)
            self.state_lbl.config(text=s["StateText"])
            self.reason_lbl.config(text=s["EndReason"])
            self.status_lbl.config(text="Inactivo · última sesión: %s" % s["EndReason"])
            self.cycles_lbl.config(text=str(s["Cycles"]))
            self.clicks_lbl.config(text=str(s["Clicks"]))
            self.elapsed_lbl.config(text=s["Elapsed"])
            self.remaining_lbl.config(text="-")
            self.info_lbls["next"].config(text="-")
            self.progress["value"] = 0
            self.show_settings()
            if s["State"] == "Error":
                messagebox.showerror("AutoClicker", "La automatización terminó con error:\n%s" % s["LastError"], parent=self.root)
        if app.backend.can_read_position:
            try:
                x, y = app.backend.position()
                self.cursor_lbl.config(text="Cursor: X %d  Y %d  · %s" % (x, y, app.monitor_label(x, y)))
                if self.map_layout and getattr(self, "cursor_marker", None):
                    scale, ox, oy, l, t = self.map_layout
                    mx, my = ox + (x - l) * scale, oy + (y - t) * scale
                    self.map.coords(self.cursor_marker, mx - 3, my - 3, mx + 3, my + 3)
            except Exception:  # noqa: BLE001
                pass
        buf = app.store.log_buffer
        if len(buf) != self.log_shown:
            self.log_shown = len(buf)
            self.log_text.configure(state="normal")
            self.log_text.delete("1.0", "end")
            self.log_text.insert("end", "\n".join(buf[-400:]))
            self.log_text.see("end")
            self.log_text.xview_moveto(0)
            self.log_text.configure(state="disabled")

    def on_close(self):
        if self.app.engine.busy:
            if not messagebox.askyesno("Salir", "La automatización está en curso. ¿Detenerla y salir?", parent=self.root):
                return
            self.app.engine.stop("Ventana cerrada")
            self.app.engine.join(2)
            self.app.complete_session()
        self.app.store.log("Info", "Ventana cerrada.")
        self.root.destroy()


def run_gui(app):
    w = MainWindow(app)
    w.root.mainloop()
