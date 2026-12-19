package io.github.oniiniuqrat.autoclicker

import android.app.Activity
import android.os.Bundle
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/** Pantalla de prueba (solo depuración): una lista larga desplazable para verificar el deslizamiento. */
class SwipeTargetActivity : Activity() {
    lateinit var scroll: ScrollView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        for (i in 1..200) col.addView(TextView(this).apply { text = "Fila $i"; textSize = 22f; setPadding(24, 24, 24, 24) })
        scroll = ScrollView(this).apply { addView(col) }
        setContentView(scroll)
    }
}
