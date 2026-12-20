package io.github.oniiniuqrat.autoclicker

import android.annotation.SuppressLint
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import io.github.oniiniuqrat.autoclicker.core.EngineState
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

/**
 * Botón flotante propio (TYPE_ACCESSIBILITY_OVERLAY), estilo AnyDesk: se muestra solo mientras hay
 * una ejecución (Iniciar o Simular), se arrastra libremente y es semitransparente. Inactivo muestra el icono
 * de la app; activo, el color del estado. Al tocarlo despliega un menú radial (semicírculo) hacia
 * el centro de la pantalla con lo básico: Iniciar/Pausar, Detener, Emergencia y Abrir app, más el
 * estado. Los toques automáticos que caen sobre el botón lo atraviesan (no lo activan).
 */
class FloatingPanel(private val svc: ClickService) {
    private val wm = svc.getSystemService(WindowManager::class.java)
    private val dp = svc.resources.displayMetrics.density
    private val fabSize = (52 * dp).toInt()
    private val radius = (165 * dp).toInt()
    /** Hasta este instante (uptime) se ignoran los toques: los está enviando el propio motor. */
    @Volatile var ignoreTouchUntil = 0L
    /** Termina la macro en curso (usado por la prueba instrumentada). */
    var finishMacro: Runnable? = null
    private val root = object : FrameLayout(svc) {
        override fun dispatchTouchEvent(ev: MotionEvent): Boolean =
            if (android.os.SystemClock.uptimeMillis() < ignoreTouchUntil) true else super.dispatchTouchEvent(ev)
    }
    private val disc = View(svc)
    private val fab = TextView(svc)
    private val fabOval = GradientDrawable().apply { shape = GradientDrawable.OVAL }
    private val appIcon = svc.packageManager.getApplicationIcon(svc.packageName)
    private val status = TextView(svc)
    private val items = ArrayList<TextView>()
    private val playBtn: TextView
    private var expanded = false
    private var confirmUntil = 0L
    private var shown = false
    private var onRight = false
    private var anchorX = 0                                   // borde izquierdo del botón
    private var centerY = (200 * dp).toInt()
    @Volatile private var bounds = Rect()
    private val params = WindowManager.LayoutParams(
        fabSize, fabSize,
        WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
        PixelFormat.TRANSLUCENT,
    ).apply { gravity = Gravity.TOP or Gravity.START }

    private val ticker = object : Runnable {
        override fun run() { update(); svc.main.postDelayed(this, 200) }
    }

    init {
        fab.apply { textSize = 20f; gravity = Gravity.CENTER; setTextColor(Color.WHITE); contentDescription = "AutoClicker: abrir o cerrar menú" }
        status.apply { setTextColor(Color.WHITE); textSize = 13f; text = "Listo" }
        fun item(icon: String, desc: String, color: String, action: () -> Unit) = TextView(svc).apply {
            text = icon; textSize = 20f; gravity = Gravity.CENTER; setTextColor(Color.WHITE); contentDescription = desc
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor(color)) }
            setOnClickListener { action() }
        }.also { items.add(it) }
        playBtn = item("▶", "Iniciar o pausar", C_GREEN) { if (svc.engine.isBusy) svc.engine.togglePause() else start() }
        item("■", "Detener", C_RED) { svc.engine.stop("Detenido desde el botón flotante") }
        item("⚠", "Parada de emergencia", C_DARKRED) { svc.engine.emergency() }
        item("⤢", "Abrir AutoClicker", C_GRAY) {
            svc.startActivity(Intent(svc, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            setExpanded(false)
        }
        enableDrag()
        paintFab()
        layout()
    }

    /** Recalcula ventana y posiciones: el botón queda pegado al borde y el menú se abre hacia dentro. */
    private fun layout() {
        val s = svc.screenSize()
        root.removeAllViews()
        val half = fabSize / 2
        if (!expanded) {
            params.width = fabSize; params.height = fabSize
            anchorX = anchorX.coerceIn(0, maxOf(0, s.x - fabSize))
            params.x = anchorX
            centerY = centerY.coerceIn(half, s.y - half)
            params.y = centerY - half
            root.addView(fab, FrameLayout.LayoutParams(fabSize, fabSize))
        } else {
            centerY = centerY.coerceIn(radius, maxOf(radius, s.y - radius))
            val size = radius * 2
            params.width = size; params.height = size
            onRight = anchorX + half > s.x / 2                  // el menú se abre hacia el centro
            val cx = anchorX + half                              // centro del botón en pantalla
            params.x = cx - radius; params.y = centerY - radius
            val r = radius.toFloat()
            disc.background = GradientDrawable().apply {         // semicírculo del lado del menú
                setColor(Color.parseColor("#E61E2128"))
                cornerRadii = if (onRight) floatArrayOf(r, r, 0f, 0f, 0f, 0f, r, r) else floatArrayOf(0f, 0f, r, r, r, r, 0f, 0f)
            }
            root.addView(disc, FrameLayout.LayoutParams(radius, size).apply { leftMargin = if (onRight) 0 else radius })
            val dir = if (onRight) -1 else 1
            val ring = radius - (40 * dp).toInt()
            val iconSize = (50 * dp).toInt()
            val angles = doubleArrayOf(-62.0, -21.0, 21.0, 62.0)
            items.forEachIndexed { i, v ->
                val a = Math.toRadians(angles[i])
                val x = radius + dir * (ring * cos(a)).toInt() - iconSize / 2
                val y = radius + (ring * sin(a)).toInt() - iconSize / 2
                root.addView(v, FrameLayout.LayoutParams(iconSize, iconSize).apply { leftMargin = x; topMargin = y })
            }
            val sw = (ring - half - iconSize / 2 - (4 * dp).toInt()).coerceAtLeast((60 * dp).toInt())
            status.gravity = if (onRight) Gravity.END or Gravity.CENTER_VERTICAL else Gravity.START or Gravity.CENTER_VERTICAL
            val sx = if (onRight) radius - half - (6 * dp).toInt() - sw else radius + half + (6 * dp).toInt()
            root.addView(status, FrameLayout.LayoutParams(sw, (60 * dp).toInt()).apply { leftMargin = sx; topMargin = radius - (30 * dp).toInt() })
            root.addView(fab, FrameLayout.LayoutParams(fabSize, fabSize).apply { leftMargin = radius - half; topMargin = radius - half })
        }
        bounds = Rect(params.x, params.y, params.x + params.width, params.y + params.height)
        if (shown) wm.updateViewLayout(root, params)
    }

    private fun setExpanded(v: Boolean) { expanded = v; layout() }

    /** Abre el menú (usado por la prueba que genera las capturas de la ficha). */
    fun expandForTest() = setExpanded(true)

    @SuppressLint("ClickableViewAccessibility")
    private fun enableDrag() {
        var sx = 0f; var sy = 0f; var px = 0; var py = 0; var moved = false
        fab.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { sx = e.rawX; sy = e.rawY; px = anchorX; py = centerY; moved = false }
                MotionEvent.ACTION_MOVE -> {
                    if (abs(e.rawX - sx) > 10 * dp || abs(e.rawY - sy) > 10 * dp) moved = true
                    if (moved) {
                        expanded = false
                        anchorX = px + (e.rawX - sx).toInt()
                        centerY = py + (e.rawY - sy).toInt()
                        layout()
                    }
                }
                MotionEvent.ACTION_UP -> if (!moved) { setExpanded(!expanded); fab.performClick() }
            }
            true
        }
    }

    private fun start() {
        val confirmed = System.currentTimeMillis() < confirmUntil
        when (val r = svc.startActive(false, confirmed)) {
            null -> { confirmUntil = 0; setExpanded(false) }
            "CONFIRMAR_INFINITO" -> { confirmUntil = System.currentTimeMillis() + 4000; status.text = "Sin límites: toque ▶ otra vez (4 s)" }
            else -> { status.text = r; Toast.makeText(svc, r, Toast.LENGTH_LONG).show() }
        }
    }

    /** true si (x, y) cae sobre el botón o el menú: el servicio lo vuelve transparente a ese toque. */
    fun covers(x: Int, y: Int) = shown && bounds.contains(x, y)

    /** Deja pasar (o no) los toques a la app de abajo. Llamar en el hilo principal. */
    fun passThrough(on: Boolean) {
        val f = WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        params.flags = if (on) params.flags or f else params.flags and f.inv()
        if (shown) wm.updateViewLayout(root, params)
    }

    fun refreshFlags() {
        val s = Repo.store(svc).settings
        root.alpha = s.overlayAlpha
        params.flags = if (s.keepScreenOn)
            params.flags or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        else params.flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON.inv()
        if (shown) wm.updateViewLayout(root, params)
    }

    val isShown get() = shown
    val isExpanded get() = expanded

    /** Centro del botón en pantalla (usado por la prueba instrumentada). */
    fun fabCenter() = android.graphics.Point(anchorX + fabSize / 2, centerY)

    fun show() {
        if (shown) return
        refreshFlags()
        layout()
        wm.addView(root, params); shown = true
        svc.main.post(ticker)
    }

    fun hide() {
        svc.main.removeCallbacks(ticker)
        if (shown) runCatching { wm.removeView(root) }
        shown = false
    }

    /** Inactivo: icono de la app. Activo: círculo del color del estado con su símbolo. */
    private fun paintFab() {
        val e = svc.engine
        if (!e.isBusy) { fab.background = appIcon; fab.text = ""; return }
        fabOval.setColor(Color.parseColor(when (e.state) {
            EngineState.RUNNING -> C_GREEN; EngineState.WAITING -> C_BLUE; EngineState.PAUSED -> C_ORANGE; else -> C_RED
        }))
        fab.background = fabOval
        fab.text = if (e.isPaused) "❚❚" else "●"
    }

    private var wasBusy = false
    private fun update() {
        val e = svc.engine
        paintFab()
        val pausable = e.isBusy && !e.isPaused
        playBtn.text = if (pausable) "❚❚" else "▶"
        (playBtn.background as GradientDrawable).setColor(Color.parseColor(if (pausable) C_ORANGE else C_GREEN))
        if (e.isBusy) {
            val rem = e.sessionRemainingMs()
            val what = when (e.state) { EngineState.WAITING -> "Espera"; EngineState.PAUSED -> "Pausa"; else -> "Ejecutando" }
            status.text = "$what\nCiclos ${e.cycles.get()} · Toques ${e.clicks.get()}\nRestan ${if (rem < 0) "∞" else "$rem ms"}"
            wasBusy = true
        } else if (wasBusy) {
            wasBusy = false
            val msg = "Finalizado: ${e.endReason}\nCiclos ${e.cycles.get()} · Toques ${e.clicks.get()}"
            status.text = "Fin\nCiclos ${e.cycles.get()} · Toques ${e.clicks.get()}"
            Toast.makeText(svc, msg, Toast.LENGTH_LONG).show()
            svc.onEngineFinished()
        }
    }

    companion object {
        const val C_GREEN = "#2EBD6B"; const val C_BLUE = "#4C8DFF"; const val C_ORANGE = "#D97706"
        const val C_RED = "#E5484D"; const val C_DARKRED = "#991B1B"; const val C_GRAY = "#4B5260"
    }

    // ----------------------------------------------------------- captura
    /** Capa transparente a pantalla completa: el toque se registra y NO llega a la app de abajo. */
    @SuppressLint("ClickableViewAccessibility")
    fun capture(swipe: Boolean, onGesture: (Int, Int, Int, Int, Int) -> Unit) {
        val layer = FrameLayout(svc).apply { setBackgroundColor(Color.parseColor("#334C8DFF")) }
        val hint = TextView(svc).apply {
            text = if (swipe) "Deslice el dedo como quiere que se repita\n(esperar 30 s para cancelar)"
                   else "Toque la posición que desea guardar\n(esperar 30 s para cancelar)"
            setTextColor(Color.WHITE); textSize = 16f; gravity = Gravity.CENTER
            setBackgroundColor(Color.parseColor("#CC16181D")); setPadding(24, 24, 24, 24)
        }
        layer.addView(hint, FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER))
        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT,
        ).apply { gravity = Gravity.TOP or Gravity.START }
        var done = false
        val close = Runnable { if (!done) { done = true; runCatching { wm.removeView(layer) } } }
        var dx = 0; var dy = 0; var dt = 0L
        layer.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { dx = e.rawX.toInt(); dy = e.rawY.toInt(); dt = e.eventTime }
                MotionEvent.ACTION_UP -> if (!done) {
                    close.run()
                    if (swipe) onGesture(dx, dy, e.rawX.toInt(), e.rawY.toInt(), (e.eventTime - dt).toInt().coerceIn(50, 5000))
                    else onGesture(dx, dy, dx, dy, 0)
                }
            }
            true
        }
        wm.addView(layer, lp)
        svc.main.postDelayed(close, 30_000)
    }

    /**
     * Captura de macro: graba toques y deslizamientos en secuencia con sus tiempos. Android (hasta la versión 13)
     * no deja observar los toques de otras apps sin bloquearlos, así que una capa casi transparente recibe cada gesto
     * y, al soltar, lo reproduce al instante sobre la app de abajo (que reacciona con normalidad). "✓ Terminar" guarda;
     * sin actividad 10 min se cierra.
     * Cada acción es (x1, y1, t1, x2, y2, t2) con t en ms.
     */
    fun captureMacro(onDone: (List<LongArray>) -> Unit) {
        val events = ArrayList<LongArray>()
        val layer = FrameLayout(svc).apply { setBackgroundColor(Color.parseColor("#0F4C8DFF")) }
        val hint = TextView(svc).apply {
            setTextColor(Color.WHITE); textSize = 13f; gravity = Gravity.CENTER
            setBackgroundColor(Color.parseColor("#CC16181D")); setPadding(20, 10, 20, 10)
            text = "● Grabando macro · acciones: 0\nCada gesto se repite al soltar"
        }
        val finish = TextView(svc).apply {
            text = "✓  Terminar y guardar"; setTextColor(Color.WHITE); textSize = 14f; gravity = Gravity.CENTER
            background = GradientDrawable().apply { cornerRadius = 12 * dp; setColor(Color.parseColor(C_GREEN)) }
            setPadding(24, 12, 24, 12)
        }
        val top = LinearLayout(svc).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER_HORIZONTAL; addView(hint); addView(finish) }
        layer.addView(top, FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT,
            Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply { topMargin = (28 * dp).toInt() })
        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT,
        ).apply { gravity = Gravity.TOP or Gravity.START }
        var done = false
        val close = Runnable { if (!done) { done = true; runCatching { wm.removeView(layer) }; onDone(events) } }
        finish.setOnClickListener { close.run() }
        finishMacro = close
        var d = LongArray(3)
        fun touchable(on: Boolean) {
            val f = WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
            lp.flags = if (on) lp.flags and f.inv() else lp.flags or f
            if (!done) runCatching { wm.updateViewLayout(layer, lp) }
        }
        // Mientras se reproduce un gesto la capa no graba. Si el gesto reproducido llega a la capa (el sistema aún no
        // aplicó FLAG_NOT_TOUCHABLE), se descarta y se reintenta (máx. 3) cuando la capa ya deja pasar los toques.
        var replaying = false
        var bounced = false
        var tries = 0
        fun replayNow(ev: LongArray) {
            bounced = false
            svc.replay(ev[0].toInt(), ev[1].toInt(), ev[3].toInt(), ev[4].toInt(), ev[5] - ev[2]) {
                svc.main.postDelayed({
                    if (bounced && tries < 3) { tries++; replayNow(ev) }
                    else { replaying = false; touchable(true) }
                }, 120)
            }
        }
        layer.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> if (replaying) bounced = true else d = longArrayOf(e.rawX.toLong(), e.rawY.toLong(), e.eventTime)
                MotionEvent.ACTION_UP -> if (!replaying) {
                    val ev = longArrayOf(d[0], d[1], d[2], e.rawX.toLong(), e.rawY.toLong(), e.eventTime)
                    events += ev
                    hint.text = "● Grabando macro · acciones: ${events.size}\nCada gesto se repite al soltar"
                    svc.main.removeCallbacks(close); svc.main.postDelayed(close, 600_000)
                    replaying = true; tries = 0
                    touchable(false)
                    svc.main.postDelayed({ replayNow(ev) }, 80)
                }
            }
            true
        }
        wm.addView(layer, lp)
        svc.main.postDelayed(close, 600_000)
    }

    /** Muestra brevemente una cruz en (x, y) sin tocar ("probar posición"). */
    fun marker(x: Int, y: Int) {
        val size = (36 * dp).toInt()
        val v = TextView(svc).apply { text = "✚"; textSize = 28f; setTextColor(Color.parseColor("#E5484D")); gravity = Gravity.CENTER }
        val lp = WindowManager.LayoutParams(size, size, WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT).apply { gravity = Gravity.TOP or Gravity.START; this.x = x - size / 2; this.y = y - size / 2 }
        wm.addView(v, lp)
        svc.main.postDelayed({ runCatching { wm.removeView(v) } }, 1500)
    }
}
