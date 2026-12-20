package io.github.oniiniuqrat.autoclicker

import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.github.oniiniuqrat.autoclicker.core.EnginePlan
import io.github.oniiniuqrat.autoclicker.core.Point
import io.github.oniiniuqrat.autoclicker.core.TapType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Prueba de extremo a extremo en emulador: el servicio real envía 3 toques y un botón los recibe. */
@RunWith(AndroidJUnit4::class)
class RealTapTest {
    /** Ejecuta un comando de shell y espera a que termine (hay que leer su salida completa). */
    private fun shell(cmd: String): String {
        val pfd = InstrumentationRegistry.getInstrumentation()
            .getUiAutomation(android.app.UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES).executeShellCommand(cmd)
        return android.os.ParcelFileDescriptor.AutoCloseInputStream(pfd).use { it.readBytes().decodeToString() }
    }

    @Test fun serviceTapsRealButton() {
        val pkg = "io.github.oniiniuqrat.autoclicker"
        shell("settings put secure accessibility_enabled 1")
        shell("settings put secure enabled_accessibility_services $pkg/$pkg.ClickService")
        var waited = 0
        while (ClickService.instance == null && waited < 20_000) { Thread.sleep(250); waited += 250 }
        val svc = ClickService.instance
        assertNotNull("El servicio de accesibilidad no se conectó. Ajuste: " +
            shell("settings get secure enabled_accessibility_services") + " | " +
            shell("dumpsys accessibility").lines().filter { "ClickService" in it || "Enabled services" in it || "Bound services" in it }.take(6), svc)

        ActivityScenario.launch(TapTargetActivity::class.java).use { sc ->
            Thread.sleep(1500)
            var cx = 0; var cy = 0
            var act: TapTargetActivity? = null
            sc.onActivity { a ->
                act = a
                val loc = IntArray(2); a.target.getLocationOnScreen(loc)
                cx = loc[0] + a.target.width / 2; cy = loc[1] + a.target.height / 2
            }
            val plan = EnginePlan(listOf(Point("Boton", cx, cy, order = 1)), 300, 0, TapType.SINGLE, 80, 600,
                3, 0, 0, 0, false, 1_000_000)
            svc!!.engine.start(plan)
            svc.engine.join(15_000)
            Thread.sleep(800)
            assertEquals("Motivo: ${svc.engine.endReason}", 3L, svc.engine.clicks.get())
            assertEquals("Toques recibidos por el botón", 3, act!!.taps.get())
        }
    }

    /** Un punto justo sobre el botón flotante no debe abrir su menú ni detener la ejecución. */
    @Test fun tapOnFloatingButtonDoesNotInterrupt() {
        val pkg = "io.github.oniiniuqrat.autoclicker"
        shell("settings put secure accessibility_enabled 1")
        shell("settings put secure enabled_accessibility_services $pkg/$pkg.ClickService")
        var waited = 0
        while (ClickService.instance == null && waited < 20_000) { Thread.sleep(250); waited += 250 }
        val svc = ClickService.instance
        assertNotNull("El servicio de accesibilidad no se conectó", svc)
        ActivityScenario.launch(TapTargetActivity::class.java).use {
            Thread.sleep(1500)
            val c = svc!!.showPanelForTest()
            Thread.sleep(500)
            val plan = EnginePlan(listOf(Point("SobreBoton", c.x, c.y, order = 1)), 300, 0, TapType.SINGLE, 80, 600,
                5, 0, 0, 0, false, 1_000_000)
            svc.engine.start(plan)
            svc.engine.join(15_000)
            Thread.sleep(500)
            assertEquals("Motivo: ${svc.engine.endReason}", 5L, svc.engine.cycles.get())
            assertEquals("Toques", 5L, svc.engine.clicks.get())
            assertEquals("El menú no debe abrirse con los toques automáticos", false, svc.panelExpanded)
        }
    }

    /** Un deslizamiento real hacia arriba debe desplazar una lista larga. */
    @Test fun swipeScrollsRealList() {
        val pkg = "io.github.oniiniuqrat.autoclicker"
        shell("settings put secure accessibility_enabled 1")
        shell("settings put secure enabled_accessibility_services $pkg/$pkg.ClickService")
        var waited = 0
        while (ClickService.instance == null && waited < 20_000) { Thread.sleep(250); waited += 250 }
        val svc = ClickService.instance
        assertNotNull("El servicio de accesibilidad no se conectó", svc)
        ActivityScenario.launch(SwipeTargetActivity::class.java).use { sc ->
            Thread.sleep(1500)
            var x = 0; var y1 = 0; var y2 = 0; var act: SwipeTargetActivity? = null
            sc.onActivity { a ->
                act = a
                val loc = IntArray(2); a.scroll.getLocationOnScreen(loc)
                x = loc[0] + a.scroll.width / 2; y1 = loc[1] + a.scroll.height * 3 / 4; y2 = loc[1] + a.scroll.height / 4
            }
            val plan = EnginePlan(listOf(Point("Desliza", x, y1, order = 1, action = "Swipe", endX = x, endY = y2, swipeMs = 300)),
                300, 0, TapType.SINGLE, 80, 600, 1, 0, 0, 0, false, 1_000_000)
            svc!!.engine.start(plan)
            svc.engine.join(15_000)
            Thread.sleep(800)
            var scrolled = 0
            sc.onActivity { scrolled = act!!.scroll.scrollY }
            assertEquals("Motivo: ${svc.engine.endReason}", 1L, svc.engine.clicks.get())
            assertTrue("La lista debe desplazarse (scrollY = $scrolled)", scrolled > 100)
        }
    }

    /** Durante la grabación de una macro, un toque real llega a la app de abajo (se reproduce) y queda grabado. */
    @Test fun macroCapturePassesTapsThrough() {
        val pkg = "io.github.oniiniuqrat.autoclicker"
        shell("settings put secure accessibility_enabled 1")
        shell("settings put secure enabled_accessibility_services $pkg/$pkg.ClickService")
        var waited = 0
        while (ClickService.instance == null && waited < 20_000) { Thread.sleep(250); waited += 250 }
        val svc = ClickService.instance
        assertNotNull("El servicio de accesibilidad no se conectó", svc)
        ActivityScenario.launch(TapTargetActivity::class.java).use { sc ->
            Thread.sleep(1500)
            var cx = 0f; var cy = 0f; var act: TapTargetActivity? = null
            sc.onActivity { a ->
                act = a
                val loc = IntArray(2); a.target.getLocationOnScreen(loc)
                cx = loc[0] + a.target.width / 2f; cy = loc[1] + a.target.height / 2f
            }
            val recorded = java.util.concurrent.atomic.AtomicReference<List<LongArray>?>(null)
            svc!!.main.post { svc.startMacro { recorded.set(it) } }
            Thread.sleep(1000)
            val ua = InstrumentationRegistry.getInstrumentation().getUiAutomation(android.app.UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
            val t = android.os.SystemClock.uptimeMillis()
            val down = android.view.MotionEvent.obtain(t, t, android.view.MotionEvent.ACTION_DOWN, cx, cy, 0)
            val up = android.view.MotionEvent.obtain(t, t + 60, android.view.MotionEvent.ACTION_UP, cx, cy, 0)
            down.source = android.view.InputDevice.SOURCE_TOUCHSCREEN; up.source = android.view.InputDevice.SOURCE_TOUCHSCREEN
            ua.injectInputEvent(down, true); ua.injectInputEvent(up, true)
            Thread.sleep(1500)
            svc.finishMacroForTest()
            Thread.sleep(800)
            assertEquals("Acciones grabadas", 1, recorded.get()?.size ?: -1)
            assertEquals("El toque debe llegar al botón de la app de abajo", 1, act!!.taps.get())
        }
    }
}
