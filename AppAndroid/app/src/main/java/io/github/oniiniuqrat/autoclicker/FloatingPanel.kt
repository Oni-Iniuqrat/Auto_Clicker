package io.github.oniiniuqrat.autoclicker

import android.annotation.SuppressLint
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import io.github.oniiniuqrat.autoclicker.core.EngineState
import kotlin.math.abs

/**
 * Panel flotante minimalista en la capa de accesibilidad (TYPE_ACCESSIBILITY_OVERLAY):
 * un botón redondo semitransparente y arrastrable que se despliega en un menú
 * (Iniciar, Pausar, Detener, Emergencia, Ocultar, Abrir app). Mantiene la pantalla
 * encendida mientras está visible (si está activado en Configuración).
 */
class FloatingPanel(private val svc: ClickService) {
    private val wm = svc.getSystemService(WindowManager::class.java)
    private val dp = svc.resources.displayMetrics.density
    private val root = LinearLayout(svc).apply { orientation = LinearLayout.VERTICAL }
    private val fab = TextView(svc)
    private val menu = LinearLayout(svc).apply { orientation = LinearLayout.VERTICAL; visibility = View.GONE }
    private val status = TextView(svc)
    private val pauseBtn: Button
    private var confirmUntil = 0L
    private var shown = false
    private val params = WindowManager.LayoutParams(
        WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
        PixelFormat.TRANSLUCENT,
    ).apply { gravity = Gravity.TOP or Gravity.START; x = (8 * dp).toInt(); y = (120 * dp).toInt() }

    private val ticker = object : Runnable {
        override fun run() { update(); svc.main.postDelayed(this, 200) }
    }

    init {
        val size = (52 * dp).toInt()
        fab.apply {
            text = "▶"; textSize = 20f; gravity = Gravity.CENTER; setTextColor(Color.WHITE)
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor("#6B7280")) }
            layoutParams = LinearLayout.LayoutParams(size, size)
            contentDescription = "AutoClicker: abrir menú"
        }
        status.apply { setTextColor(Color.WHITE); textSize = 11f; setPadding((6 * dp).toInt(), 0, (6 * dp).toInt(), (4 * dp).toInt()) }
        menu.background = GradientDrawable().apply { cornerRadius = 12 * dp; setColor(Color.parseColor("#E61E2128")) }
        menu.setPadding((6 * dp).toInt(), (6 * dp).toInt(), (6 * dp).toInt(), (6 * dp).toInt())
        menu.addView(status)
        fun btn(label: String, color: String, action: () -> Unit) = Button(svc).apply {
            text = label; isAllCaps = false; setTextColor(Color.WHITE); textSize = 13f
            background = GradientDrawable().apply { cornerRadius = 8 * dp; setColor(Color.parseColor(color)) }
            layoutParams = LinearLayout.LayoutParams((150 * dp).toInt(), (40 * dp).toInt()).apply { topMargin = (4 * dp).toInt() }
            setOnClickListener { action() }
        }.also { menu.addView(it) }
        btn("▶ Iniciar", "#2EBD6B") { start(false) }
        btn("Simular (sin toques)", "#4C8DFF") { start(true) }
        pauseBtn = btn("❚❚ Pausar", "#D97706") { svc.engine.togglePause() }
        btn("■ Detener", "#E5484D") { svc.engine.stop("Detenido desde el panel") }
        btn("⚠ Emergencia", "#991B1B") { svc.engine.emergency() }
        btn("Ocultar menú", "#3A3F4B") { menu.visibility = View.GONE }
        btn("Abrir AutoClicker", "#3A3F4B") {
            svc.startActivity(Intent(svc, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            menu.visibility = View.GONE
        }
        root.addView(fab)
        root.addView(menu)
        enableDrag()
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun enableDrag() {
        var sx = 0f; var sy = 0f; var px = 0; var py = 0; var moved = false
        fab.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { sx = e.rawX; sy = e.rawY; px = params.x; py = params.y; moved = false }
                MotionEvent.ACTION_MOVE -> {
                    val dx = e.rawX - sx; val dy = e.rawY - sy
                    if (abs(dx) > 10 * dp || abs(dy) > 10 * dp) moved = true
                    if (moved) { params.x = px + dx.toInt(); params.y = py + dy.toInt(); if (shown) wm.updateViewLayout(root, params) }
                }
                MotionEvent.ACTION_UP -> if (!moved) {
                    menu.visibility = if (menu.visibility == View.VISIBLE) View.GONE else View.VISIBLE
                    fab.performClick()
                }
            }
            true
        }
    }

    private fun start(dry: Boolean) {
        val confirmed = System.currentTimeMillis() < confirmUntil
        when (val r = svc.startActive(dry, confirmed)) {
            null -> { confirmUntil = 0; menu.visibility = View.GONE }
            "CONFIRMAR_INFINITO" -> { confirmUntil = System.currentTimeMillis() + 4000; status.text = "Sin límites: pulse otra vez en 4 s para confirmar" }
            else -> status.text = r
        }
    }

    fun refreshFlags() {
        val s = Repo.store(svc).settings
        root.alpha = s.overlayAlpha
        params.flags = if (s.keepScreenOn)
            params.flags or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        else params.flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON.inv()
        if (shown) wm.updateViewLayout(root, params)
    }

    fun show() {
        if (shown) return
        refreshFlags()
        wm.addView(root, params); shown = true
        svc.main.post(ticker)
    }

    fun hide() {
        svc.main.removeCallbacks(ticker)
        if (shown) runCatching { wm.removeView(root) }
        shown = false
    }

    private var wasBusy = false
    private fun update() {
        val e = svc.engine
        val color = when (e.state) {
            EngineState.RUNNING -> "#2EBD6B"; EngineState.WAITING -> "#4C8DFF"
            EngineState.PAUSED -> "#D97706"; EngineState.ERROR -> "#E5484D"; else -> "#6B7280"
        }
        (fab.background as GradientDrawable).setColor(Color.parseColor(color))
        fab.text = if (e.isBusy) (if (e.isPaused) "❚❚" else "●") else "▶"
        pauseBtn.text = if (e.isPaused) "▶ Reanudar" else "❚❚ Pausar"
        if (e.isBusy) {
            val rem = e.sessionRemainingMs()
            status.text = "Ciclos ${e.cycles.get()} · Toques ${e.clicks.get()}\nSiguiente ${e.remainingMs} ms · Restante ${if (rem < 0) "sin límite" else "$rem ms"}"
            wasBusy = true
        } else if (wasBusy) {
            wasBusy = false
            status.text = "Fin: ${e.endReason}\nCiclos ${e.cycles.get()} · Toques ${e.clicks.get()}"
            svc.onEngineFinished()
        }
    }

    // ----------------------------------------------------------- captura
    /** Capa transparente a pantalla completa: el toque se registra y NO llega a la app de abajo. */
    @SuppressLint("ClickableViewAccessibility")
    fun capture(onPoint: (Int, Int) -> Unit) {
        val layer = FrameLayout(svc).apply { setBackgroundColor(Color.parseColor("#334C8DFF")) }
        val hint = TextView(svc).apply {
            text = "Toque la posición que desea guardar\n(atrás o esperar 30 s para cancelar)"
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
        layer.setOnTouchListener { _, e ->
            if (e.action == MotionEvent.ACTION_UP && !done) {
                close.run()
                onPoint(e.rawX.toInt(), e.rawY.toInt())
            }
            true
        }
        wm.addView(layer, lp)
        svc.main.postDelayed(close, 30_000)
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
