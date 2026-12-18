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
import android.widget.Toast
import io.github.oniiniuqrat.autoclicker.core.EngineState
import kotlin.math.abs

/**
 * Botón flotante en la capa de accesibilidad (TYPE_ACCESSIBILITY_OVERLAY). Inactivo muestra el
 * icono de la app; activo cambia de color según el estado. Al tocarlo despliega su propio menú
 * (en la misma ventana, no en otra), hacia arriba si el botón está en la mitad inferior de la
 * pantalla y hacia abajo en caso contrario, alineado al lado donde esté el botón.
 * Mantiene la pantalla encendida mientras está visible (si está activado en Configuración).
 */
class FloatingPanel(private val svc: ClickService) {
    private val wm = svc.getSystemService(WindowManager::class.java)
    private val dp = svc.resources.displayMetrics.density
    private val fabSize = (52 * dp).toInt()
    private val menuW = (240 * dp).toInt()
    private val root = LinearLayout(svc).apply { orientation = LinearLayout.VERTICAL }
    private val fab = TextView(svc)
    private val fabOval = GradientDrawable().apply { shape = GradientDrawable.OVAL }
    private val appIcon = svc.packageManager.getApplicationIcon(svc.packageName)
    private val menu = LinearLayout(svc).apply { orientation = LinearLayout.VERTICAL; visibility = View.GONE }
    private val status = TextView(svc)
    private val pauseBtn: Button
    private var confirmUntil = 0L
    private var shown = false
    private var anchorX = (8 * dp).toInt()
    private var anchorY = (120 * dp).toInt()
    private val params = WindowManager.LayoutParams(
        WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
        PixelFormat.TRANSLUCENT,
    ).apply { gravity = Gravity.TOP or Gravity.START }

    private val ticker = object : Runnable {
        override fun run() { update(); svc.main.postDelayed(this, 200) }
    }

    init {
        fab.apply {
            textSize = 20f; gravity = Gravity.CENTER; setTextColor(Color.WHITE)
            layoutParams = LinearLayout.LayoutParams(fabSize, fabSize)
            contentDescription = "AutoClicker: abrir menú"
        }
        status.apply {
            setTextColor(Color.WHITE); textSize = 14f
            setPadding((8 * dp).toInt(), (4 * dp).toInt(), (8 * dp).toInt(), (6 * dp).toInt())
            text = "Listo. Toque Iniciar o Simular."
        }
        menu.background = GradientDrawable().apply { cornerRadius = 14 * dp; setColor(Color.parseColor("#F01E2128")) }
        menu.setPadding((8 * dp).toInt(), (8 * dp).toInt(), (8 * dp).toInt(), (8 * dp).toInt())
        menu.addView(status, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        fun btn(label: String, color: String, action: () -> Unit) = Button(svc).apply {
            text = label; isAllCaps = false; setTextColor(Color.WHITE); textSize = 15f; gravity = Gravity.CENTER_VERTICAL or Gravity.START
            setPadding((12 * dp).toInt(), 0, (8 * dp).toInt(), 0)
            background = GradientDrawable().apply { cornerRadius = 10 * dp; setColor(Color.parseColor(color)) }
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, (46 * dp).toInt()).apply { topMargin = (6 * dp).toInt() }
            setOnClickListener { action() }
        }.also { menu.addView(it) }
        btn("▶  Iniciar", C_GREEN) { start(false) }
        btn("◎  Simular (sin tocar)", C_BLUE) { start(true) }
        pauseBtn = btn("❚❚  Pausar", C_ORANGE) { svc.engine.togglePause() }
        btn("■  Detener", C_RED) { svc.engine.stop("Detenido desde el panel") }
        btn("⚠  Parada de emergencia", C_DARKRED) { svc.engine.emergency() }
        btn("▾  Contraer menú", C_GRAY) { setExpanded(false) }
        btn("⤢  Abrir AutoClicker", C_GRAY) {
            svc.startActivity(Intent(svc, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            setExpanded(false)
        }
        root.addView(fab)
        enableDrag()
        paintFab()
    }

    private fun screen(): Pair<Int, Int> = svc.screenSize().let { it.x to it.y }

    /** Coloca el menú encima o debajo del botón y alinea la ventana para que el botón no se mueva. */
    private fun layout() {
        val expanded = menu.visibility == View.VISIBLE
        val (sw, sh) = screen()
        root.removeAllViews()
        var h = fabSize
        var w = fabSize
        val right = anchorX + fabSize / 2 > sw / 2
        if (expanded) {
            menu.measure(View.MeasureSpec.makeMeasureSpec(menuW, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
            h += menu.measuredHeight; w = menuW
        }
        val up = expanded && anchorY + fabSize / 2 > sh / 2
        val menuLp = LinearLayout.LayoutParams(menuW, LinearLayout.LayoutParams.WRAP_CONTENT)
        val fabLp = LinearLayout.LayoutParams(fabSize, fabSize).apply { gravity = if (right) Gravity.END else Gravity.START }
        if (up) { root.addView(menu, menuLp); root.addView(fab, fabLp) } else { root.addView(fab, fabLp); if (expanded) root.addView(menu, menuLp) }
        params.x = if (right) anchorX + fabSize - w else anchorX
        params.y = if (up) anchorY - (h - fabSize) else anchorY
        if (shown) wm.updateViewLayout(root, params)
    }

    private fun setExpanded(v: Boolean) { menu.visibility = if (v) View.VISIBLE else View.GONE; layout() }

    @SuppressLint("ClickableViewAccessibility")
    private fun enableDrag() {
        var sx = 0f; var sy = 0f; var px = 0; var py = 0; var moved = false
        fab.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { sx = e.rawX; sy = e.rawY; px = anchorX; py = anchorY; moved = false }
                MotionEvent.ACTION_MOVE -> {
                    val dx = e.rawX - sx; val dy = e.rawY - sy
                    if (abs(dx) > 10 * dp || abs(dy) > 10 * dp) moved = true
                    if (moved) { anchorX = px + dx.toInt(); anchorY = py + dy.toInt(); layout() }
                }
                MotionEvent.ACTION_UP -> if (!moved) { setExpanded(menu.visibility != View.VISIBLE); fab.performClick() }
            }
            true
        }
    }

    private fun start(dry: Boolean) {
        val confirmed = System.currentTimeMillis() < confirmUntil
        when (val r = svc.startActive(dry, confirmed)) {
            null -> { confirmUntil = 0; setExpanded(false) }
            "CONFIRMAR_INFINITO" -> { confirmUntil = System.currentTimeMillis() + 4000; status.text = "Sin límites: pulse otra vez Iniciar antes de 4 s para confirmar"; layout() }
            else -> { status.text = r; layout() }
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
        pauseBtn.text = if (e.isPaused) "▶  Reanudar" else "❚❚  Pausar"
        if (e.isBusy) {
            val rem = e.sessionRemainingMs()
            val what = when (e.state) { EngineState.WAITING -> "Espera inicial"; EngineState.PAUSED -> "En pausa"; else -> "Ejecutando" }
            status.text = "$what\nCiclos ${e.cycles.get()} · Toques ${e.clicks.get()}\nSiguiente toque: ${e.remainingMs} ms\nRestante: ${if (rem < 0) "sin límite" else "$rem ms"}"
            wasBusy = true
        } else if (wasBusy) {
            wasBusy = false
            val msg = "Finalizado: ${e.endReason}\nCiclos ${e.cycles.get()} · Toques ${e.clicks.get()}"
            status.text = msg
            Toast.makeText(svc, msg, Toast.LENGTH_LONG).show()
            svc.onEngineFinished()
        }
        if (menu.visibility == View.VISIBLE) {
            val h = menu.height
            menu.measure(View.MeasureSpec.makeMeasureSpec(menuW, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
            if (menu.measuredHeight != h) layout()
        }
    }

    companion object {
        const val C_GREEN = "#2EBD6B"; const val C_BLUE = "#4C8DFF"; const val C_ORANGE = "#D97706"
        const val C_RED = "#E5484D"; const val C_DARKRED = "#991B1B"; const val C_GRAY = "#4B5260"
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
