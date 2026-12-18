package io.github.oniiniuqrat.autoclicker

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.FrameLayout
import java.util.concurrent.atomic.AtomicInteger

/** Pantalla de prueba (solo depuración): un botón grande que cuenta los toques recibidos. */
class TapTargetActivity : Activity() {
    lateinit var target: Button
    val taps = AtomicInteger(0)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        target = Button(this).apply { text = "Objetivo"; setOnClickListener { taps.incrementAndGet() } }
        setContentView(FrameLayout(this).apply {
            addView(target, FrameLayout.LayoutParams(600, 400, Gravity.CENTER))
        })
    }
}
