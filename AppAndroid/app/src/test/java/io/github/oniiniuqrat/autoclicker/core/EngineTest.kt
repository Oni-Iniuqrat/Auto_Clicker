package io.github.oniiniuqrat.autoclicker.core

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Collections

/** Pruebas de la lógica pura (sin emulador). Replican las del motor de escritorio. */
class EngineTest {
    private val taps = Collections.synchronizedList(mutableListOf<Pair<Int, Int>>())
    private val tapper = Tapper { x, y, _, _, _ -> taps += x to y; true }
    private val screen = ScreenBounds { x, y -> x in 0 until 1080 && y in 0 until 2400 }

    private fun plan(pts: List<Point>, interval: Int = 50, cycles: Long = 0, clicks: Long = 0, durMs: Long = 0,
                     delay: Int = 0, fixed: Boolean = false, safety: Long = 1_000_000, type: TapType = TapType.SINGLE) =
        EnginePlan(pts.mapIndexed { i, p -> p.copy(order = i + 1) }, interval, delay, type, 10, 100, cycles, clicks, durMs, 0, fixed, safety)

    @Test fun cyclesAndTimingPrecision() {
        val e = ClickEngine(tapper, screen)
        e.start(plan(listOf(Point("A", 10, 10)), interval = 100, cycles = 5))
        assertTrue(e.join(10_000))
        assertEquals(5L, e.cycles.get()); assertEquals(5, taps.size); assertEquals("Ciclos completados", e.endReason)
        assertTrue("precisión ${e.activeMs} ms (ideal 400)", e.activeMs in 395..520)
    }

    @Test fun multipointOrderAndDisabledSkipped() {
        val e = ClickEngine(tapper, screen)
        e.start(plan(listOf(Point("A", 1, 1), Point("B", 2, 2, enabled = false), Point("C", 3, 3)), interval = 10, cycles = 2))
        e.join(5000)
        assertEquals(listOf(1 to 1, 3 to 3, 1 to 1, 3 to 3), taps.toList())
    }

    @Test fun doubleTapAndMaxClicks() {
        val e = ClickEngine(tapper, screen)
        e.start(plan(listOf(Point("A", 1, 1)), interval = 10, clicks = 6, type = TapType.DOUBLE))
        e.join(5000)
        assertEquals(6L, e.clicks.get()); assertEquals("Cantidad de toques alcanzada", e.endReason)
    }

    @Test fun pauseNotCountedInDuration() {
        val e = ClickEngine(tapper, screen)
        e.start(plan(listOf(Point("A", 1, 1)), interval = 50, durMs = 500))
        Thread.sleep(150); e.setPaused(true); Thread.sleep(400)
        assertEquals(EngineState.PAUSED, e.state)
        e.setPaused(false)
        assertTrue(e.join(5000))
        assertEquals("Duración máxima alcanzada", e.endReason)
        assertTrue(e.activeMs < 650)
    }

    @Test fun stopDuringInitialDelay() {
        val e = ClickEngine(tapper, screen)
        e.start(plan(listOf(Point("A", 1, 1)), delay = 5000, cycles = 10))
        Thread.sleep(200); assertEquals(EngineState.WAITING, e.state)
        e.stop("prueba"); assertTrue(e.join(2000))
        assertEquals(0, taps.size); assertEquals("prueba", e.endReason)
    }

    @Test fun fixedRateNoDrift() {
        val slow = Tapper { _, _, _, _, _ -> Thread.sleep(20); true }
        val e = ClickEngine(slow, screen)
        e.start(plan(listOf(Point("A", 1, 1)), interval = 50, cycles = 11, fixed = true))
        e.join(5000)
        assertTrue("cadencia fija ${e.activeMs} ms (ideal 500)", e.activeMs in 495..600)
    }

    @Test fun rejectsOffscreenAndSafetyLimit() {
        val e = ClickEngine(tapper, screen)
        assertFalse(e.validate(plan(listOf(Point("lejos", 5000, 5000)))).isEmpty())
        e.start(plan(listOf(Point("A", 1, 1)), interval = 10, safety = 3))
        e.join(5000)
        assertEquals(3L, e.cycles.get()); assertTrue(e.endReason.contains("seguridad"))
    }

    @Test fun cancelledGesturesStopAfterThree() {
        val e = ClickEngine({ _, _, _, _, _ -> false }, screen)
        e.start(plan(listOf(Point("A", 1, 1)), interval = 10, cycles = 10))
        e.join(5000)
        assertEquals(3L, e.skipped.get()); assertTrue(e.endReason.contains("3 toques"))
    }

    @Test fun profileJsonRoundTripAndDesktopCompatibility() {
        val p = Profile("Prueba", intervalMs = 250, maxDurationMs = 1500, tapType = TapType.LONG, holdMs = 800)
        p.points += Point("A", 10, 20); p.points += Point("B", 30, 40, enabled = false, delayMs = 90)
        val back = Profile.fromJson(JSONObject(p.toJson().toString()))
        assertEquals(p.copy(id = back.id, points = back.points), back)
        assertEquals(2, back.points.size); assertEquals(90, back.points[1].delayMs)
        // Perfil creado en escritorio (sin TapType ni MaxDurationMs)
        val desk = JSONObject("""{"SchemaVersion":3,"Name":"Escritorio","IntervalMs":2000,"DoubleClick":true,"MaxDurationSec":5,
            "Points":[{"Name":"Izq","X":-1280,"Y":300,"Enabled":true,"Order":1,"DelayMs":-1}]}""")
        val d = Profile.fromJson(desk)
        assertEquals(TapType.DOUBLE, d.tapType); assertEquals(5000L, d.maxDurationMs)
    }

    @Test fun validationRejectsBadData() {
        val bad = JSONObject("""{"SchemaVersion":3,"Name":"../x","IntervalMs":5,"DoubleClick":"si","Points":[{"Name":"","X":"a","Y":1}]}""")
        assertTrue(Validation.profileErrors(bad).size >= 4)
        assertEquals(250L, Validation.parseMs("250", 10, 1000))
        for (t in listOf("0,25", "-1", "abc", "", "5")) assertEquals(null, Validation.parseMs(t, 10, 1000))
    }

    @Test fun storeLifecycleAndImportDisablesOffscreen() {
        val dir = java.nio.file.Files.createTempDirectory("acv3").toFile()
        try {
            val st = Store(dir)
            st.ensureProfiles()
            assertTrue(st.list().containsAll(listOf("Trabajo", "Navegacion", "Pruebas")))
            val p = st.create("Mi perfil"); p.points += Point("A", 5, 5); st.save(p)
            st.rename("Mi perfil", "Renombrado"); assertTrue(st.exists("Renombrado")); assertFalse(st.exists("Mi perfil"))
            val text = st.load("Renombrado").apply { points += Point("Fuera", 99_999, 5) }.toJson().toString()
            val (imp, disabled) = st.import(text, screen)
            assertEquals(1, disabled); assertTrue(imp.name.contains("importado"))
            assertEquals("navegacion-web.json", Store.slug("Navegación Web"))
        } finally { dir.deleteRecursively() }
    }

    @Test fun swipeExecutesAndCounts() {
        val swipes = Collections.synchronizedList(mutableListOf<List<Int>>())
        val e = ClickEngine(tapper, screen, Swiper { x1, y1, x2, y2, ms -> swipes += listOf(x1, y1, x2, y2, ms); true })
        val pts = listOf(Point("D", 500, 1800, action = "Swipe", endX = 500, endY = 600, swipeMs = 250), Point("T", 10, 10))
        e.start(plan(pts, interval = 20, cycles = 2)); e.join(5000)
        assertEquals(2, swipes.size); assertEquals(listOf(500, 1800, 500, 600, 250), swipes[0])
        assertEquals(2, taps.size); assertEquals(4L, e.clicks.get())
    }

    @Test fun swipeValidationAndJson() {
        val e = ClickEngine(tapper, screen)
        val off = plan(listOf(Point("D", 10, 10, action = "Swipe", endX = 5000, endY = 10)), cycles = 1)
        assertTrue(e.validate(off).any { "fin del deslizamiento" in it })
        val pr = Profile("S").apply { points += Point("D", 1, 2, action = "Swipe", endX = 3, endY = 4, swipeMs = 400) }
        val back = Profile.fromJson(JSONObject(pr.toJson().toString())).points[0]
        assertTrue(back.isSwipe); assertEquals(3, back.endX); assertEquals(400, back.swipeMs)
        val bad = JSONObject(pr.toJson().toString())
        bad.getJSONArray("Points").getJSONObject(0).put("SwipeMs", 10)
        assertTrue(Validation.profileErrors(bad).any { "SwipeMs" in it })
        val old = JSONObject("""{"Name":"Viejo","IntervalMs":1000,"Points":[{"Name":"A","X":1,"Y":1}]}""")
        assertFalse(Profile.fromJson(old).points[0].isSwipe)
    }

    @Test fun macroToPointsConvertsTapsSwipesAndDelays() {
        val ev = listOf(longArrayOf(10, 20, 1000, 10, 20, 1050), longArrayOf(100, 900, 1550, 100, 300, 1800),
            longArrayOf(50, 60, 2800, 55, 62, 2820))
        val pts = macroToPoints(ev) { "M$it" }
        assertEquals(listOf("Click", "Swipe", "Click"), pts.map { it.action })
        assertEquals(250, pts[1].swipeMs); assertEquals(300, pts[1].endY)
        assertEquals(listOf(500, 1000, -1), pts.map { it.delayMs })
    }
}
