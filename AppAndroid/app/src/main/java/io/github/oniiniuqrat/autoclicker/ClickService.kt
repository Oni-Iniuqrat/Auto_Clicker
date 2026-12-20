package io.github.oniiniuqrat.autoclicker

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.graphics.Point as AndroidPoint
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import io.github.oniiniuqrat.autoclicker.core.ClickEngine
import io.github.oniiniuqrat.autoclicker.core.EnginePlan
import io.github.oniiniuqrat.autoclicker.core.Profile
import io.github.oniiniuqrat.autoclicker.core.ScreenBounds
import io.github.oniiniuqrat.autoclicker.core.TapType
import io.github.oniiniuqrat.autoclicker.core.Swiper
import io.github.oniiniuqrat.autoclicker.core.Tapper
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Servicio de accesibilidad: realiza los toques (dispatchGesture), muestra el panel flotante
 * (capa de accesibilidad, sin permiso de superposición) y escucha la tecla de volumen solo
 * mientras el motor está activo. No lee el contenido de otras apps.
 */
class ClickService : AccessibilityService() {

    companion object {
        @Volatile var instance: ClickService? = null
            private set
        const val TAP_STROKE_MS = 40L
        private const val PASS_THROUGH_MS = 50L
        private const val LONG_PRESS_MS = 1000L
        private const val DOUBLE_PRESS_MS = 400L
    }

    val main = Handler(Looper.getMainLooper())
    lateinit var engine: ClickEngine
        private set
    private var panel: FloatingPanel? = null

    val bounds = ScreenBounds { x, y -> val s = screenSize(); x in 0 until s.x && y in 0 until s.y }

    private val tapper = Tapper { x, y, type, gap, hold ->
        when (type) {
            TapType.SINGLE -> gesture(x, y, TAP_STROKE_MS)
            TapType.LONG -> gesture(x, y, hold.toLong())
            TapType.DOUBLE -> gesture(x, y, TAP_STROKE_MS) && run { if (gap > 0) Thread.sleep(gap.toLong()); true } && gesture(x, y, TAP_STROKE_MS)
        }
    }

    private val swiper = Swiper { x1, y1, x2, y2, ms -> gesture(x1, y1, ms.toLong(), x2, y2) }

    override fun onServiceConnected() {
        instance = this
        engine = ClickEngine(tapper, bounds, swiper)
        Repo.store(this).ensureProfiles()
        panel = FloatingPanel(this)                       // se muestra solo al iniciar una ejecución
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) = Unit

    override fun onInterrupt() { if (::engine.isInitialized) engine.stop("Interrumpido por el sistema") }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        shutdown()
        return super.onUnbind(intent)
    }

    override fun onDestroy() { shutdown(); super.onDestroy() }

    private fun shutdown() {
        if (::engine.isInitialized) engine.emergency()
        panel?.hide(); panel = null
        instance = null
    }

    fun screenSize(): AndroidPoint {
        val wm = getSystemService(WindowManager::class.java)
        return if (Build.VERSION.SDK_INT >= 30) {
            val b = wm.currentWindowMetrics.bounds
            AndroidPoint(b.width(), b.height())
        } else {
            AndroidPoint().also { @Suppress("DEPRECATION") wm.defaultDisplay.getRealSize(it) }
        }
    }

    /** Toque bloqueante desde el hilo del motor. false si el sistema lo canceló. */
    /** Toque (sin fin) o deslizamiento (con toX/toY) mediante dispatchGesture. */
    private fun gesture(x: Int, y: Int, durationMs: Long, toX: Int? = null, toY: Int? = null): Boolean {
        val path = Path().apply { moveTo(x.toFloat(), y.toFloat()); if (toX != null && toY != null) lineTo(toX.toFloat(), toY.toFloat()) }
        val g = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, durationMs.coerceAtLeast(1)))
            .build()
        val latch = CountDownLatch(1)
        var ok = false
        val cb = object : GestureResultCallback() {
            override fun onCompleted(d: GestureDescription?) { ok = true; latch.countDown() }
            override fun onCancelled(d: GestureDescription?) { latch.countDown() }
        }
        // Si el punto cae sobre el botón flotante, la ventana se vuelve transparente al toque.
        val p = panel
        val through = p != null && (p.covers(x, y) || (toX != null && toY != null && p.covers(toX, toY)))
        if (through) {
            p!!.ignoreTouchUntil = android.os.SystemClock.uptimeMillis() + PASS_THROUGH_MS + durationMs + 300
            main.post { p.passThrough(true) }; Thread.sleep(PASS_THROUGH_MS)
        }
        main.post { if (!dispatchGesture(g, cb, null)) latch.countDown() }
        latch.await(durationMs + 2000, TimeUnit.MILLISECONDS)
        if (through) main.post { p!!.passThrough(false) }   // el bloqueo de toques caduca solo
        return ok
    }

    // ---------------------------------------------------------------- control
    fun activeProfile(): Profile {
        val st = Repo.store(this)
        return st.load(st.settings.activeProfile)
    }

    /** Inicia con el perfil activo. Devuelve null si inició, o el motivo por el que no. */
    fun startActive(dryRun: Boolean, confirmedInfinite: Boolean): String? {
        if (engine.isBusy) return "Ya está en ejecución."
        val st = Repo.store(this)
        val plan = EnginePlan.from(activeProfile(), st.settings.safetyMaxCycles, dryRun)
        val errors = engine.validate(plan)
        if (errors.isNotEmpty()) return errors.joinToString("\n")
        if (plan.isInfinite && st.settings.confirmInfinite && !confirmedInfinite) return "CONFIRMAR_INFINITO"
        engine.start(plan)
        main.post { panel?.let { it.show(); it.refreshFlags() } }
        return null
    }

    /** Al terminar la ejecución, el botón flotante se oculta. */
    fun onEngineFinished() { panel?.hide() }

    /** Solo para la prueba instrumentada: muestra el botón y devuelve su centro. */
    internal fun showPanelForTest(): AndroidPoint {
        val latch = CountDownLatch(1); var c = AndroidPoint()
        main.post { panel?.let { it.show(); c = it.fabCenter() }; latch.countDown() }
        latch.await(2, TimeUnit.SECONDS); return c
    }

    internal val panelExpanded get() = panel?.isExpanded == true

    /** Solo para la prueba de capturas: abre el menú del botón flotante. */
    internal fun expandPanelForTest() { main.post { panel?.expandForTest() } }

    /** Solo para la prueba instrumentada: termina la macro en curso. */
    internal fun finishMacroForTest() { main.post { panel?.finishMacro?.run() } }

    fun reloadPanel() {
        panel?.hide()
        panel = FloatingPanel(this).also { if (engine.isBusy) it.show() }
    }

    /** Captura un toque o un deslizamiento real: devuelve inicio, fin y duración en ms. */
    fun startCapture(swipe: Boolean, onGesture: (Int, Int, Int, Int, Int) -> Unit) { panel?.capture(swipe, onGesture) }

    /**
     * Reproduce al instante un gesto grabado (toque o deslizamiento con su duración real) para que la app de abajo
     * reaccione durante la grabación de una macro. Asíncrono: done() se llama al terminar o si el sistema lo rechaza.
     */
    fun replay(x1: Int, y1: Int, x2: Int, y2: Int, ms: Long, done: () -> Unit) {
        val path = Path().apply { moveTo(x1.toFloat(), y1.toFloat()); if (x1 != x2 || y1 != y2) lineTo(x2.toFloat(), y2.toFloat()) }
        val g = GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(path, 0, ms.coerceIn(1, 10_000))).build()
        val cb = object : GestureResultCallback() {
            override fun onCompleted(d: GestureDescription?) = done()
            override fun onCancelled(d: GestureDescription?) = done()
        }
        if (!dispatchGesture(g, cb, main)) done()
    }

    /** Graba una macro (toques y deslizamientos con sus tiempos). */
    fun startMacro(onDone: (List<LongArray>) -> Unit) { panel?.captureMacro(onDone) }

    fun showMarker(x: Int, y: Int) { panel?.marker(x, y) }

    // ---------------------------------------------------------- tecla volumen
    private var longFired = false
    private var pendingSingle: Runnable? = null
    private val longPress = Runnable { longFired = true; engine.stop("Detenido con la tecla de volumen") }

    /**
     * Solo actúa con el motor activo y si el usuario lo habilitó. Volumen-arriba nunca se intercepta.
     * Volumen-abajo: mantener 1 s = detener; doble pulsación = pausar/reanudar; pulsación simple = baja
     * el volumen igual que siempre (se reenvía al sistema tras la ventana de doble pulsación).
     */
    override fun onKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode != KeyEvent.KEYCODE_VOLUME_DOWN) return false
        if (!::engine.isInitialized || !engine.isBusy || !Repo.store(this).settings.volumeControls) return false
        when (event.action) {
            KeyEvent.ACTION_DOWN -> if (event.repeatCount == 0) {
                longFired = false
                main.postDelayed(longPress, LONG_PRESS_MS)
            }
            KeyEvent.ACTION_UP -> {
                main.removeCallbacks(longPress)
                if (longFired) return true
                val pending = pendingSingle
                if (pending != null) {
                    main.removeCallbacks(pending); pendingSingle = null
                    engine.togglePause()
                } else {
                    val r = Runnable {
                        pendingSingle = null
                        getSystemService(AudioManager::class.java).adjustSuggestedStreamVolume(
                            AudioManager.ADJUST_LOWER, AudioManager.USE_DEFAULT_STREAM_TYPE, AudioManager.FLAG_SHOW_UI)
                    }
                    pendingSingle = r
                    main.postDelayed(r, DOUBLE_PRESS_MS)
                }
            }
        }
        return true
    }
}
