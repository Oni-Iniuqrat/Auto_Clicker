"""Pruebas del núcleo Python (Linux / macOS). Solo biblioteca estándar.

Ejecutar:  python3 -m unittest discover -s Core-Py/tests -v
Las pruebas X11 reales se ejecutan si hay DISPLAY (p. ej. bajo Xvfb) y libXtst.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
CORE = os.path.dirname(HERE)
sys.path.insert(0, CORE)

from autoclicker import validation as V  # noqa: E402
from autoclicker.backends.dummy import DummyBackend  # noqa: E402
from autoclicker.engine import ClickEngine, EnginePlan  # noqa: E402
from autoclicker.storage import Point, Profile, Store, file_slug, verify_manifest, sha256_file  # noqa: E402


class TestValidation(unittest.TestCase):
    def test_numbers_comma_and_dot(self):
        self.assertEqual(V.parse_number("0,25"), 0.25)
        self.assertEqual(V.parse_number("0.25"), 0.25)
        self.assertEqual(V.parse_number(" 2 "), 2)
        self.assertEqual(V.parse_number(",5"), 0.5)
        for bad in ("1.000,5", "abc", "nan", "inf", "", None, "1e3"):
            self.assertIsNone(V.parse_number(bad), bad)

    def test_intervals(self):
        self.assertEqual(V.parse_interval_ms("0,25", "s"), 250)
        self.assertEqual(V.parse_interval_ms("0.1", "s"), 100)
        self.assertEqual(V.parse_interval_ms("1500", "ms"), 1500)
        self.assertEqual(V.parse_interval_ms("250ms", "s"), 250)
        self.assertEqual(V.parse_interval_ms("2 s", "ms"), 2000)
        self.assertIsNone(V.parse_interval_ms("0,005", "s"))
        self.assertIsNone(V.parse_interval_ms("-1", "s"))
        self.assertEqual(V.parse_interval_ms("0", "s", 0), 0)
        self.assertEqual(V.format_interval(250), "250 ms")
        self.assertEqual(V.format_interval(2500), "2.5 s")

    def test_names(self):
        self.assertTrue(V.valid_name("Navegación 2"))
        for bad in ("", "a/b", "x" * 61, "..", None, 5):
            self.assertFalse(V.valid_name(bad), bad)

    def test_profile_validation(self):
        bad = {"SchemaVersion": 3, "Name": "x", "IntervalMs": 5, "Button": "Izq", "DoubleClick": "si",
               "Points": [{"Name": "", "X": "a", "Y": 1}]}
        self.assertGreaterEqual(len(V.validate_profile_dict(bad)), 4)
        good = {"SchemaVersion": 3, "Name": "ok", "IntervalMs": 100, "Button": "Left", "DoubleClick": False,
                "Points": [{"Name": "P", "X": -1280, "Y": -200, "Enabled": True, "DelayMs": -1}]}
        self.assertEqual(V.validate_profile_dict(good), [])

    def test_shared_schema_examples_are_valid(self):
        root = os.path.dirname(CORE)
        folder = os.path.join(root, "shared", "profiles")
        files = [f for f in os.listdir(folder) if f.endswith(".json")]
        self.assertTrue(files)
        for f in files:
            with open(os.path.join(folder, f), encoding="utf-8") as fh:
                self.assertEqual(V.validate_profile_dict(json.load(fh)), [], f)


class TestStore(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="acv3-")
        self.store = Store(self.tmp)

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_default_profiles_and_permissions(self):
        self.store.ensure_profiles()
        names = [p["Name"] for p in self.store.list_profiles()]
        for n in ("Trabajo", "Navegacion", "Pruebas"):
            self.assertIn(n, names)
        if os.name == "posix":
            self.assertEqual(os.stat(self.tmp).st_mode & 0o777, 0o700)
            self.assertEqual(os.stat(self.store.config_file).st_mode & 0o777, 0o600)

    def test_profile_lifecycle(self):
        st = self.store
        p = st.create_profile("Prueba CI")
        p.points += [Point("A", 10, 20), Point("B", -1500, 300), Point("C", 100, -900)]
        st.save_profile(p)
        r = st.load_profile("Prueba CI")
        self.assertEqual([x.order for x in r.points], [1, 2, 3])
        self.assertEqual(r.points[1].x, -1500)
        st.rename_profile("Prueba CI", "Renombrado")
        self.assertTrue(st.exists("Renombrado"))
        self.assertFalse(st.exists("Prueba CI"))
        d = st.duplicate_profile("Renombrado")
        self.assertEqual(len(d.points), 3)
        self.assertNotEqual(d.points[0].id, r.points[0].id)
        exp = os.path.join(self.tmp, "exp.json")
        st.export_profile("Renombrado", exp)
        imp, dis = st.import_profile(exp)
        self.assertIn("importado", imp.name)
        st.delete_profile(d.name)
        self.assertFalse(st.exists(d.name))

    def test_import_rejects_invalid(self):
        evil = os.path.join(self.tmp, "evil.json")
        with open(evil, "w") as f:
            json.dump({"SchemaVersion": 3, "Name": "../../etc", "IntervalMs": 1, "Points": []}, f)
        with self.assertRaises(ValueError):
            self.store.import_profile(evil)
        with open(evil, "w") as f:
            f.write("no json")
        with self.assertRaises(ValueError):
            self.store.import_profile(evil)

    def test_import_disables_offscreen_points(self):
        b = DummyBackend()
        self.store.check_point = b.on_any_monitor
        src = os.path.join(self.tmp, "src.json")
        prof = Profile(name="Externo", points=[Point("dentro", 10, 10), Point("fuera", 99999, 99999)])
        with open(src, "w", encoding="utf-8") as f:
            json.dump(prof.to_dict(), f)
        imp, dis = self.store.import_profile(src)
        self.assertEqual(dis, 1)
        self.assertFalse(imp.points[1].enabled)

    def test_config_repair_and_corrupt(self):
        with open(self.store.config_file, "w") as f:
            json.dump({"Theme": "Rosa", "Defaults": {"IntervalMs": 1}, "Hotkeys": {"Stop": "Z9"}}, f)
        s2 = Store(self.tmp)
        self.assertEqual(s2.config["Theme"], "Dark")
        self.assertEqual(s2.config["Defaults"]["IntervalMs"], 2000)
        self.assertEqual(s2.config["Hotkeys"]["Stop"], "F6")
        with open(self.store.config_file, "w") as f:
            f.write("{ roto")
        s3 = Store(self.tmp)
        self.assertEqual(s3.config["Theme"], "Dark")
        self.assertTrue(any(n.startswith("config.json.corrupto-") for n in os.listdir(self.tmp)))

    def test_stats(self):
        st = self.store
        st.add_session({"Profile": "Pruebas", "Cycles": 5, "Clicks": 5, "ActiveSeconds": 4.2, "EndReason": "ok"})
        st.add_session({"Profile": "Trabajo", "Cycles": 2, "Clicks": 4, "ActiveSeconds": 1, "EndReason": "ok"})
        s = st.stats_summary()
        self.assertEqual((s["Sessions"], s["TotalCycles"], s["TotalClicks"]), (2, 7, 9))
        out = os.path.join(self.tmp, "s.csv")
        st.export_stats(out)
        with open(out, encoding="utf-8") as f:
            self.assertEqual(len(f.read().strip().splitlines()), 3)

    def test_file_slug(self):
        self.assertEqual(file_slug("Navegación Web"), "navegacion-web.json")
        self.assertEqual(file_slug("***"), "perfil.json")

    def test_manifest(self):
        base = os.path.join(self.tmp, "app")
        os.makedirs(base)
        with open(os.path.join(base, "a.txt"), "w") as f:
            f.write("hola")
        with open(os.path.join(base, "integrity.sha256"), "w") as f:
            f.write("%s  a.txt\n" % sha256_file(os.path.join(base, "a.txt")))
        self.assertEqual(verify_manifest(base)["Status"], "Ok")
        with open(os.path.join(base, "a.txt"), "w") as f:
            f.write("alterado")
        self.assertEqual(verify_manifest(base)["Status"], "Mismatch")
        with open(os.path.join(base, "integrity.sha256"), "a") as f:
            f.write("%s  ../fuera.txt\n" % ("0" * 64))
        self.assertTrue(any("no permitida" in x for x in verify_manifest(base)["Failures"]))


def _plan(points, **kw):
    p = EnginePlan(points=points, poll_hotkeys=kw.pop("poll_hotkeys", False), **kw)
    for i, pt in enumerate(p.points, 1):
        pt.order = i
    return p


class TestEngine(unittest.TestCase):
    def setUp(self):
        self.b = DummyBackend()
        self.e = ClickEngine(self.b)

    def test_cycles_and_timing_precision(self):
        self.e.start(_plan([Point("A", 10, 10)], interval_ms=100, max_cycles=5))
        self.assertTrue(self.e.join(10))
        self.assertEqual(self.e.cycles, 5)
        self.assertEqual(self.e.clicks, 5)
        self.assertEqual(self.b.clicks(), 5)
        self.assertEqual(self.e.end_reason, "Ciclos completados")
        ms = self.e.active_seconds * 1000
        self.assertTrue(395 <= ms <= 520, "precisión: %.1f ms (ideal 400)" % ms)

    def test_multipoint_order_and_negative_coords(self):
        pts = [Point("izq", -1000, 500), Point("arriba", 100, -500), Point("princ", 50, 50)]
        self.e.start(_plan(pts, interval_ms=20, max_cycles=2))
        self.e.join(5)
        moves = [(e[1], e[2]) for e in self.b.events if e[0] == "move"]
        self.assertEqual(moves[:3], [(-1000, 500), (100, -500), (50, 50)])
        self.assertEqual(self.e.cycles, 2)
        self.assertEqual(self.e.clicks, 6)

    def test_disabled_points_skipped(self):
        pts = [Point("A", 1, 1), Point("B", 2, 2, enabled=False)]
        self.e.start(_plan(pts, interval_ms=20, max_cycles=3))
        self.e.join(5)
        self.assertNotIn((2, 2), [(e[1], e[2]) for e in self.b.events])

    def test_double_click_and_max_clicks(self):
        self.e.start(_plan([Point("A", 1, 1)], interval_ms=20, double_click=True, double_click_gap_ms=10, max_clicks=6))
        self.e.join(5)
        self.assertEqual(self.e.clicks, 6)
        self.assertEqual(self.b.clicks(), 6)
        self.assertEqual(self.e.end_reason, "Cantidad de clics alcanzada")

    def test_dry_run_does_not_click(self):
        self.e.start(_plan([Point("A", 1, 1)], interval_ms=20, max_cycles=3, dry_run=True))
        self.e.join(5)
        self.assertEqual(self.b.clicks(), 0)
        self.assertEqual(self.e.clicks, 3)

    def test_pause_not_counted(self):
        self.e.start(_plan([Point("A", 1, 1)], interval_ms=50, max_duration_sec=0.5))
        time.sleep(0.15)
        self.e.set_paused(True)
        time.sleep(0.4)
        self.assertEqual(self.e.state, "Paused")
        self.e.set_paused(False)
        self.assertTrue(self.e.join(5))
        self.assertEqual(self.e.end_reason, "Duración máxima alcanzada")
        self.assertGreaterEqual(self.e.wall_seconds, 0.85)
        self.assertLess(self.e.active_seconds, 0.65)

    def test_stop_during_initial_delay(self):
        self.e.start(_plan([Point("A", 1, 1)], initial_delay_ms=5000, max_cycles=10))
        time.sleep(0.2)
        self.assertEqual(self.e.state, "Waiting")
        self.e.stop("prueba")
        self.assertTrue(self.e.join(2))
        self.assertEqual(self.e.clicks, 0)
        self.assertEqual(self.e.end_reason, "prueba")

    def test_hotkeys_stop_pause_emergency(self):
        self.e.start(_plan([Point("A", 1, 1)], interval_ms=20, poll_hotkeys=True))
        time.sleep(0.1)
        self.b.keys_down.add("F7")           # pausa
        time.sleep(0.1)
        self.assertTrue(self.e.paused)
        self.b.keys_down.discard("F7")
        time.sleep(0.05)
        self.b.keys_down.add("F8")           # emergencia
        self.assertTrue(self.e.join(2))
        self.assertEqual(self.e.end_reason, "Parada de emergencia")
        self.assertTrue(self.e.emergency)
        self.assertFalse(self.b.is_button_down("Left"))

    def test_fixed_rate_no_drift(self):
        self.e.start(_plan([Point("A", 1, 1)], interval_ms=50, max_cycles=11, fixed_rate=True))
        self.e.join(5)
        ms = self.e.active_seconds * 1000
        self.assertTrue(495 <= ms <= 600, "cadencia fija: %.1f ms (ideal 500)" % ms)

    def test_validation_rejects_offscreen(self):
        errs = self.e.validate(_plan([Point("lejos", 99999, 99999)]))
        self.assertTrue(any("fuera de los monitores" in x for x in errs))
        with self.assertRaises(ValueError):
            self.e.start(_plan([Point("lejos", 99999, 99999)]))

    def test_gap_between_monitors_rejected(self):
        # El monitor de la izquierda mide 1024 de alto: (-100, 1050) cae en el hueco.
        self.assertFalse(self.b.on_any_monitor(-100, 1050))

    def test_safety_limit(self):
        self.e.start(_plan([Point("A", 1, 1)], interval_ms=10, safety_max_cycles=3))
        self.e.join(5)
        self.assertEqual(self.e.cycles, 3)
        self.assertIn("seguridad", self.e.end_reason)


class TestSwipe(unittest.TestCase):
    def test_json_round_trip_and_old_profiles(self):
        pt = Point("D", 10, 20, action="Swipe", end_x=300, end_y=40, swipe_ms=250)
        q = Point.from_dict(json.loads(json.dumps(pt.to_dict())))
        self.assertTrue(q.is_swipe)
        self.assertEqual((q.end_x, q.end_y, q.swipe_ms), (300, 40, 250))
        self.assertFalse(Point.from_dict({"Name": "A", "X": 1, "Y": 2}).is_swipe)
        bad = {"Name": "X", "IntervalMs": 1000, "Points": [{"Name": "A", "X": 1, "Y": 1, "Action": "Swipe", "EndX": 2, "EndY": 2, "SwipeMs": 10}]}
        self.assertTrue(any("SwipeMs" in e for e in V.validate_profile_dict(bad)))
        bad["Points"][0]["Action"] = "Nada"
        self.assertTrue(any("Action" in e for e in V.validate_profile_dict(bad)))

    def test_engine_drag_events(self):
        b = DummyBackend()
        e = ClickEngine(b)
        e.start(_plan([Point("D", 100, 100, action="Swipe", end_x=400, end_y=160, swipe_ms=200)], interval_ms=50, max_cycles=1))
        self.assertTrue(e.join(5))
        self.assertEqual(e.clicks, 1)
        kinds = [ev[0] for ev in b.events]
        down, up = kinds.index("down"), kinds.index("up")
        self.assertEqual(b.events[down][1:3], (100, 100))
        self.assertEqual(b.events[up][1:3], (400, 160))
        self.assertGreaterEqual(kinds[down:up].count("move"), 5)
        self.assertTrue(0.19 <= e.active_seconds <= 0.5, "duración %.3f s" % e.active_seconds)

    def test_validate_offscreen_end(self):
        e = ClickEngine(DummyBackend())
        errs = e.validate(_plan([Point("D", 10, 10, action="Swipe", end_x=99999, end_y=10)], max_cycles=1))
        self.assertTrue(any("fin del arrastre" in x for x in errs))


class TestMacro(unittest.TestCase):
    def test_macro_to_points(self):
        from autoclicker.app import macro_to_points
        ev = [(10, 20, 1.0, 10, 20, 1.05),          # clic
              (100, 100, 1.55, 400, 120, 1.80),     # arrastre de 250 ms, 500 ms después
              (50, 60, 2.80, 52, 61, 2.82)]          # clic (movimiento < 10 px), 1 s después
        pts = macro_to_points(ev)
        self.assertEqual([p.action for p in pts], ["Click", "Swipe", "Click"])
        self.assertEqual((pts[1].end_x, pts[1].end_y, pts[1].swipe_ms), (400, 120, 250))
        self.assertEqual([p.delay_ms for p in pts], [500, 1000, -1])

    def test_recorder_with_dummy_backend(self):
        from autoclicker.app import MacroRecorder
        b = DummyBackend()
        r = MacroRecorder(b)
        time.sleep(0.35); r.step()                              # se arma (nada pulsado)
        b.move(10, 10); b.press("Left"); r.step(); b.release("Left"); r.step()
        b.move(100, 100); b.press("Left"); r.step(); b.move(300, 100); time.sleep(0.06); b.release("Left"); r.step()
        b.move(5, 5); b.keys_down.add("F9"); r.step(); b.keys_down.discard("F9"); r.step()
        b.keys_down.add("Escape")
        self.assertTrue(r.step())
        self.assertEqual(len(r.events), 3)
        self.assertEqual(r.events[1][0:2] + r.events[1][3:5], (100, 100, 300, 100))
        self.assertEqual(r.events[2][0:2], (5, 5))

    def test_remove_points_and_add_points(self):
        from autoclicker.app import App, macro_to_points
        tmp = tempfile.mkdtemp(prefix="acv3m-")
        try:
            app = App(data_dir=tmp, backend_name="dummy", skip_integrity=True)
            for i in range(5):
                app.add_point(10 * i + 1, 10)
            ids = [p.id for p in app.profile.points]
            self.assertEqual(app.remove_points(ids[1:3]), 2)
            self.assertEqual([p.order for p in app.profile.points], [1, 2, 3])
            app.add_points(macro_to_points([(1, 1, 0.0, 1, 1, 0.01)]))
            self.assertEqual(len(app.profile.points), 4)
            self.assertEqual(app.remove_points([p.id for p in app.profile.points]), 4)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)


class TestCli(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="acv3cli-")
        self.env = dict(os.environ, AUTOCLICKER_HOME=self.tmp, PYTHONPATH=CORE)

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def run_cli(self, *args):
        return subprocess.run([sys.executable, "-m", "autoclicker", "--backend", "dummy"] + list(args),
                              env=self.env, capture_output=True, text=True, timeout=60, cwd=CORE)

    def test_cli_flow(self):
        r = self.run_cli("profiles", "list")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("Pruebas", r.stdout)
        self.assertEqual(self.run_cli("profiles", "new", "CLI Test").returncode, 0)
        r = self.run_cli("points", "add", "-p", "CLI Test", "-x", "100", "-y", "200", "-n", "Botón")
        self.assertEqual(r.returncode, 0, r.stderr)
        r = self.run_cli("run", "-p", "CLI Test", "--cycles", "3", "--interval", "0,05", "--immediate")
        self.assertEqual(r.returncode, 0, r.stderr + r.stdout)
        self.assertIn("Ciclos:   3", r.stdout)
        r = self.run_cli("run", "-p", "CLI Test", "--immediate")
        self.assertEqual(r.returncode, 2, "sin límites debe exigir --yes")
        r = self.run_cli("stats", "show")
        self.assertIn("Sesiones: 1", r.stdout)
        out = os.path.join(self.tmp, "stats.csv")
        self.assertEqual(self.run_cli("stats", "export", "-o", out).returncode, 0)
        self.assertTrue(os.path.exists(out))
        self.assertEqual(self.run_cli("config", "set", "Theme", "Light").returncode, 0)
        self.assertNotEqual(self.run_cli("config", "set", "Theme", "Rosa").returncode, 0)
        r = self.run_cli("verify")
        self.assertEqual(r.returncode, 0)


@unittest.skipUnless(sys.platform.startswith("linux") and os.environ.get("DISPLAY"), "requiere X11 (DISPLAY)")
class TestX11Real(unittest.TestCase):
    """Pruebas reales con XTEST (en CI: bajo Xvfb)."""

    @classmethod
    def setUpClass(cls):
        from autoclicker.backends.x11 import X11Backend
        cls.b = X11Backend()
        ok, msg = cls.b.availability()
        if not ok:
            raise unittest.SkipTest(msg)

    def test_monitors_and_move(self):
        mons = self.b.monitors()
        self.assertTrue(mons)
        m = mons[0]
        x, y = m.x + m.width // 2, m.y + m.height // 2
        self.assertTrue(self.b.move_verified(x, y))
        self.assertEqual(self.b.position(), (x, y))

    def test_real_clicks_on_tk_button(self):
        try:
            import tkinter as tk
        except ImportError:
            self.skipTest("tkinter no disponible")
        root = tk.Tk()
        root.geometry("300x200+50+50")
        hits = []
        btn = tk.Button(root, text="Objetivo", command=lambda: hits.append(1))
        btn.pack(fill="both", expand=True)
        for _ in range(30):
            root.update()
            time.sleep(0.02)
        x = btn.winfo_rootx() + btn.winfo_width() // 2
        y = btn.winfo_rooty() + btn.winfo_height() // 2
        e = ClickEngine(self.b)
        e.start(_plan([Point("Boton", x, y)], interval_ms=150, max_cycles=3))
        t0 = time.time()
        while e.busy and time.time() - t0 < 8:
            root.update()
            time.sleep(0.005)
        for _ in range(20):
            root.update()
            time.sleep(0.01)
        root.destroy()
        self.assertEqual(e.cycles, 3)
        self.assertEqual(len(hits), 3, "clics recibidos por el botón: %d" % len(hits))

    def test_real_drag_on_tk_canvas(self):
        try:
            import tkinter as tk
        except ImportError:
            self.skipTest("tkinter no disponible")
        root = tk.Tk()
        root.geometry("400x250+60+60")
        cv = tk.Canvas(root)
        cv.pack(fill="both", expand=True)
        seen = {"down": None, "up": None, "moves": 0}
        cv.bind("<ButtonPress-1>", lambda ev: seen.update(down=(ev.x_root, ev.y_root)))
        cv.bind("<B1-Motion>", lambda ev: seen.update(moves=seen["moves"] + 1))
        cv.bind("<ButtonRelease-1>", lambda ev: seen.update(up=(ev.x_root, ev.y_root)))
        for _ in range(30):
            root.update()
            time.sleep(0.02)
        x, y = cv.winfo_rootx() + 50, cv.winfo_rooty() + 50
        e = ClickEngine(self.b)
        e.start(_plan([Point("D", x, y, action="Swipe", end_x=x + 200, end_y=y + 80, swipe_ms=300)], interval_ms=100, max_cycles=1))
        t0 = time.time()
        while e.busy and time.time() - t0 < 8:
            root.update()
            time.sleep(0.005)
        for _ in range(20):
            root.update()
            time.sleep(0.01)
        root.destroy()
        self.assertEqual(seen["down"], (x, y))
        self.assertEqual(seen["up"], (x + 200, y + 80))
        self.assertGreaterEqual(seen["moves"], 5)


if __name__ == "__main__":
    unittest.main(verbosity=2)
