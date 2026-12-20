package io.github.oniiniuqrat.autoclicker

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings as SysSettings
import android.text.InputType
import android.view.View
import android.view.ViewGroup
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.Spinner
import android.widget.TextView
import android.widget.Toast
import io.github.oniiniuqrat.autoclicker.core.EngineState
import io.github.oniiniuqrat.autoclicker.core.Point
import io.github.oniiniuqrat.autoclicker.core.macroToPoints
import io.github.oniiniuqrat.autoclicker.core.Profile
import io.github.oniiniuqrat.autoclicker.core.Store
import io.github.oniiniuqrat.autoclicker.core.TapType
import io.github.oniiniuqrat.autoclicker.core.Validation

/**
 * Pantalla principal: estado del servicio, perfil, ejecución (todo en ms), puntos y configuración.
 * Sin bibliotecas externas: vistas del framework construidas por código.
 */
class MainActivity : Activity() {
    private val store: Store get() = Repo.store(this)
    private lateinit var profile: Profile
    private val ui = Handler(Looper.getMainLooper())
    private lateinit var col: LinearLayout
    private lateinit var page: LinearLayout
    private var accent = Color.parseColor(FloatingPanel.C_GRAY)
    private lateinit var scroll: ScrollView
    private var lastHeader: TextView? = null
    private lateinit var settingsHeader: TextView
    private lateinit var serviceText: TextView
    private lateinit var liveText: TextView
    private lateinit var profileSpinner: Spinner
    private lateinit var pointsBox: LinearLayout
    private val fields = HashMap<String, EditText>()
    private lateinit var tapSpinner: Spinner
    private lateinit var immediateCheck: CheckBox
    private lateinit var fixedRateCheck: CheckBox
    private var loading = false

    private val tick = object : Runnable { override fun run() { refreshLive(); ui.postDelayed(this, 300) } }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        profile = store.ensureProfiles()
        page = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16), dp(16), dp(16), dp(32)) }
        col = page
        scroll = ScrollView(this).apply { addView(page) }
        setContentView(scroll)
        buildService(); buildProfile(); buildExecution(); buildPoints(); buildControls(); buildSettings()
        showProfile()
        if (!store.settings.helpShown) { store.settings.helpShown = true; store.saveSettings(); guide() }
    }

    override fun onResume() { super.onResume(); ui.post(tick) }
    override fun onPause() { super.onPause(); ui.removeCallbacks(tick); saveFromUi(silent = true) }

    // ------------------------------------------------------------ utilidades
    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    /** Sección desplegable con el color de su función (misma gama que el menú flotante). */
    private fun section(t: String, color: String, open: Boolean = true) {
        accent = Color.parseColor(color)
        val body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(4), dp(4), dp(4), dp(4)); visibility = if (open) View.VISIBLE else View.GONE }
        val header = TextView(this).apply {
            textSize = 17f; setTextColor(Color.WHITE); setPadding(dp(14), dp(12), dp(14), dp(12))
            background = GradientDrawable().apply { cornerRadius = dp(10).toFloat(); setColor(accent) }
            fun mark() { text = (if (body.visibility == View.VISIBLE) "▾  " else "▸  ") + t }
            mark()
            setOnClickListener { body.visibility = if (body.visibility == View.VISIBLE) View.GONE else View.VISIBLE; mark() }
        }
        lastHeader = header
        page.addView(header, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(14) })
        page.addView(body)
        col = body
    }
    private fun label(t: String) = TextView(this).apply { text = t }.also { col.addView(it) }
    private fun row(vararg views: View) = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        views.forEach { addView(it, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)) }
    }.also { col.addView(it) }
    private fun button(t: String, f: () -> Unit) = Button(this).apply {
        text = t; isAllCaps = false; setTextColor(Color.WHITE); backgroundTintList = ColorStateList.valueOf(accent); setOnClickListener { guard(f) }
    }
    private fun toast(m: String) = Toast.makeText(this, m, Toast.LENGTH_LONG).show()
    private fun guard(f: () -> Unit) = try { f() } catch (e: Exception) { AlertDialog.Builder(this).setTitle("AutoClicker").setMessage(e.message).setPositiveButton("Aceptar", null).show() }
    private fun msField(key: String, labelText: String) {
        label(labelText)
        fields[key] = EditText(this).apply { inputType = InputType.TYPE_CLASS_NUMBER; setSingleLine() }.also { col.addView(it) }
    }
    private fun ask(title: String, initial: String = "", numeric: Boolean = false, onOk: (String) -> Unit) {
        val e = EditText(this).apply { setText(initial); if (numeric) inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_SIGNED }
        AlertDialog.Builder(this).setTitle(title).setView(e).setNegativeButton("Cancelar", null)
            .setPositiveButton("Aceptar") { _, _ -> guard { onOk(e.text.toString()) } }.show()
    }
    private fun confirm(msg: String, onYes: () -> Unit) =
        AlertDialog.Builder(this).setMessage(msg).setNegativeButton("No", null).setPositiveButton("Sí") { _, _ -> guard(onYes) }.show()
    private val svc get() = ClickService.instance

    // ------------------------------------------------------------- servicio
    /** Barra superior: título e iconos de Ayuda, Configuración y Accesibilidad. */
    private fun buildService() {
        fun icon(t: String, desc: String, f: () -> Unit) = TextView(this).apply {
            text = t; textSize = 22f; gravity = android.view.Gravity.CENTER; contentDescription = desc
            setPadding(dp(10), dp(6), dp(10), dp(6)); setOnClickListener { guard(f) }
        }
        LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = android.view.Gravity.CENTER_VERTICAL
            addView(TextView(this@MainActivity).apply { text = "AutoClicker Secure"; textSize = 22f }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            addView(icon("ⓘ", "Ayuda") { guide() })
            addView(icon("⚙", "Configuración") {
                if (!settingsBodyVisible()) settingsHeader.performClick()
                scroll.post { scroll.smoothScrollTo(0, settingsHeader.top) }
            })
            addView(icon("♿", "Ajustes de accesibilidad") { startActivity(Intent(SysSettings.ACTION_ACCESSIBILITY_SETTINGS)) })
        }.also { col.addView(it) }
        serviceText = label("")
    }

    private fun settingsBodyVisible() = settingsHeader.text.startsWith("▾")

    private fun guide() = AlertDialog.Builder(this).setTitle("Configuración necesaria").setMessage(
        """
        1. Accesibilidad: Ajustes > Accesibilidad > Apps descargadas > AutoClicker Secure > activar.
        2. Android 13 o posterior: si el interruptor aparece bloqueado, vaya a Ajustes > Apps > AutoClicker Secure > menú ⋮ > "Permitir ajustes restringidos" y repita el paso 1.
        3. MIUI / HyperOS (para que el sistema no detenga el servicio):
           • Ajustes > Apps > AutoClicker Secure > Inicio automático: activado.
           • Ahorro de batería: "Sin restricciones".
           • Otros permisos: "Mostrar ventanas emergentes mientras se ejecuta en segundo plano".
           • En Recientes, mantenga pulsada la app y toque el candado.
        4. Botón flotante: aparece al pulsar Iniciar o Simular y se oculta al terminar. Arrástrelo a donde prefiera; al tocarlo se abre su menú: ▶/❚❚ reanudar o pausar, ■ detener, ⚠ emergencia, ⤢ abrir la app. Los toques automáticos que caen sobre él lo atraviesan.
           El escudo que Android pone en el borde (acceso directo de accesibilidad) no es de la app ni hace falta: quítelo en Ajustes > Accesibilidad > AutoClicker Secure > desactivar "Acceso directo" (o arrástrelo hasta "Ocultar" si el sistema lo ofrece).
        5. Control por volumen (con el motor activo): mantener volumen-abajo 1 s = detener; doble pulsación = pausar/reanudar. Una pulsación normal baja el volumen como siempre.
        La app no tiene acceso a Internet ni lee el contenido de la pantalla.
        """.trimIndent()).setPositiveButton("Entendido", null)
        .setNeutralButton("Abrir información de la app") { _, _ ->
            startActivity(Intent(SysSettings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.fromParts("package", packageName, null)))
        }.show()

    // --------------------------------------------------------------- perfil
    private fun buildProfile() {
        section("Perfil", FloatingPanel.C_BLUE)
        profileSpinner = Spinner(this).also { col.addView(it) }
        profileSpinner.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(p: AdapterView<*>?, v: View?, pos: Int, id: Long) {
                if (loading) return
                val name = p?.getItemAtPosition(pos) as String
                if (name != profile.name) guard { saveFromUi(silent = true); selectProfile(name) }
            }
            override fun onNothingSelected(p: AdapterView<*>?) = Unit
        }
        row(button("Nuevo") { ask("Nombre del nuevo perfil", store.uniqueName("Nuevo perfil")) { selectProfile(store.create(it).name) } },
            button("Renombrar") { ask("Nuevo nombre", profile.name) { selectProfile(store.rename(profile.name, it).name) } },
            button("Duplicar") { selectProfile(store.duplicate(profile.name).name) })
        row(button("Eliminar") { confirm("¿Eliminar el perfil '${profile.name}'?") { store.delete(profile.name); selectProfile(store.settings.activeProfile) } },
            button("Exportar") { exportProfile() },
            button("Importar") { importProfile() })
    }

    private fun selectProfile(name: String) {
        profile = store.load(name)
        store.settings.activeProfile = profile.name; store.saveSettings()
        showProfile()
    }

    private fun refreshProfileSpinner() {
        loading = true
        val names = store.list()
        profileSpinner.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, names)
        profileSpinner.setSelection(names.indexOf(profile.name).coerceAtLeast(0))
        loading = false
    }

    // ------------------------------------------------------------ ejecución
    private fun buildExecution() {
        section("Ejecución (tiempos en ms)", FloatingPanel.C_GREEN)
        msField("interval", "Intervalo entre toques (ms, mínimo 10)")
        immediateCheck = CheckBox(this).apply { text = "Iniciar inmediatamente" }.also { col.addView(it) }
        msField("delay", "Espera inicial (ms)")
        label("Tipo de toque")
        tapSpinner = Spinner(this).apply {
            adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_spinner_dropdown_item, listOf("Toque sencillo", "Doble toque", "Toque largo"))
        }.also { col.addView(it) }
        msField("gap", "Separación del doble toque (ms, 0-2000)")
        msField("hold", "Duración del toque largo (ms, 1-60000)")
        msField("cycles", "Cantidad de ciclos (0 = sin límite)")
        msField("clicks", "Cantidad de toques (0 = sin límite)")
        msField("duration", "Duración máxima (ms, 0 = sin límite; no cuenta pausas)")
        msField("cyclePause", "Pausa extra entre ciclos (ms)")
        fixedRateCheck = CheckBox(this).apply { text = "Cadencia fija (compensa la duración del toque)" }.also { col.addView(it) }
        col.addView(button("Guardar ejecución") { saveFromUi(silent = false) })
    }

    private fun showProfile() {
        refreshProfileSpinner()
        val p = profile
        fields["interval"]!!.setText(p.intervalMs.toString()); fields["delay"]!!.setText(p.initialDelayMs.toString())
        fields["gap"]!!.setText(p.doubleGapMs.toString()); fields["hold"]!!.setText(p.holdMs.toString())
        fields["cycles"]!!.setText(p.maxCycles.toString()); fields["clicks"]!!.setText(p.maxClicks.toString())
        fields["duration"]!!.setText(p.maxDurationMs.toString()); fields["cyclePause"]!!.setText(p.cyclePauseMs.toString())
        immediateCheck.isChecked = p.startImmediate; fixedRateCheck.isChecked = p.fixedRate
        tapSpinner.setSelection(p.tapType.ordinal)
        refreshPoints()
    }

    /** Lee, valida y guarda. Devuelve false (y avisa) si hay errores. */
    private fun saveFromUi(silent: Boolean): Boolean {
        if (!::profile.isInitialized) return false
        val errs = mutableListOf<String>()
        fun ms(k: String, min: Long, max: Long, name: String): Long? =
            Validation.parseMs(fields[k]!!.text.toString().ifBlank { "0" }, min, max).also { if (it == null) errs += "$name: entero entre $min y $max." }
        val interval = ms("interval", 10, 86_400_000, "Intervalo"); val delay = ms("delay", 0, 3_600_000, "Espera inicial")
        val gap = ms("gap", 0, 2000, "Separación"); val hold = ms("hold", 1, 60_000, "Toque largo")
        val cycles = ms("cycles", 0, 1_000_000_000, "Ciclos"); val clicks = ms("clicks", 0, 1_000_000_000, "Toques")
        val dur = ms("duration", 0, 604_800_000, "Duración"); val pause = ms("cyclePause", 0, 86_400_000, "Pausa")
        if (errs.isNotEmpty()) { if (!silent) toast(errs.joinToString("\n")); return false }
        profile.apply {
            intervalMs = interval!!.toInt(); initialDelayMs = delay!!.toInt(); doubleGapMs = gap!!.toInt(); holdMs = hold!!.toInt()
            maxCycles = cycles!!; maxClicks = clicks!!; maxDurationMs = dur!!; cyclePauseMs = pause!!.toInt()
            startImmediate = immediateCheck.isChecked; fixedRate = fixedRateCheck.isChecked
            tapType = TapType.values()[tapSpinner.selectedItemPosition]
        }
        store.save(profile)
        if (!silent) toast("Guardado")
        return true
    }

    // --------------------------------------------------------------- puntos
    private fun buildPoints() {
        section("Puntos", FloatingPanel.C_ORANGE)
        row(button("Capturar deslizamiento") { capture(swipe = true) }, button("Capturar macro") { captureMacro() })
        row(button("Capturar tocando la pantalla") { capture(swipe = false) }, button("Agregar manual") { addManual() },
            button("🗑") {
                if (profile.points.isEmpty()) return@button
                confirm("¿Eliminar los ${profile.points.size} puntos del perfil '${profile.name}'?") { profile.points.clear(); store.save(profile); refreshPoints() }
            }.apply { contentDescription = "Eliminar todos los puntos" })
            .getChildAt(2).layoutParams = LinearLayout.LayoutParams(dp(56), ViewGroup.LayoutParams.WRAP_CONTENT)
        pointsBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }.also { col.addView(it) }
    }

    private fun refreshPoints() {
        pointsBox.removeAllViews()
        if (profile.points.isEmpty()) { pointsBox.addView(TextView(this).apply { text = "(sin puntos)" }); return }
        for (pt in profile.points) {
            pointsBox.addView(TextView(this).apply {
                text = "${pt.order}. ${pt.name}  (${pt.x}, ${pt.y})" +
                    (if (pt.isSwipe) "  ${arrow(pt)} (${pt.endX}, ${pt.endY}) ${pt.swipeMs} ms" else "") +
                    "  ${if (pt.enabled) "activo" else "inactivo"}" +
                    if (pt.delayMs >= 0) "  · ${pt.delayMs} ms" else ""
                textSize = 16f; setPadding(0, dp(10), 0, dp(10)); alpha = if (pt.enabled) 1f else 0.5f
                setOnClickListener { editPoint(pt) }
            })
        }
    }

    /** Flecha de la dirección dominante de un deslizamiento. */
    private fun arrow(pt: Point): String {
        val dx = pt.endX - pt.x; val dy = pt.endY - pt.y
        return if (kotlin.math.abs(dx) >= kotlin.math.abs(dy)) (if (dx >= 0) "→" else "←") else (if (dy >= 0) "↓" else "↑")
    }

    private fun captureMacro() {
        val s = svc ?: throw IllegalStateException("Active primero el servicio de accesibilidad.")
        moveTaskToBack(true)
        s.startMacro { events ->
            guard {
                startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT))
                if (events.isEmpty()) { toast("Macro sin acciones."); return@guard }
                if (profile.points.size + events.size > 500) throw IllegalStateException("Máximo de 500 puntos por perfil.")
                val pts = macroToPoints(events) { "Macro ${it + 1}" }
                pts.forEach { it.name = profile.nextPointName(); profile.points += it; profile.renumber() }
                store.save(profile); refreshPoints()
                toast("Macro guardada: ${pts.size} acciones (${pts.count { it.isSwipe }} deslizamientos).")
            }
        }
    }

    private fun capture(swipe: Boolean) {
        val s = svc ?: throw IllegalStateException("Active primero el servicio de accesibilidad.")
        moveTaskToBack(true)
        s.startCapture(swipe) { x, y, ex, ey, ms ->
            guard {
                val isSwipe = swipe && (kotlin.math.abs(ex - x) > 20 || kotlin.math.abs(ey - y) > 20)
                profile.points += Point(profile.nextPointName(), x, y).apply {
                    if (isSwipe) { action = "Swipe"; endX = ex; endY = ey; swipeMs = ms }
                }
                profile.renumber(); store.save(profile)
                startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT))
                refreshPoints()
                toast(if (isSwipe) "Deslizamiento guardado: ($x, $y) → ($ex, $ey), $ms ms"
                      else "Punto guardado: ($x, $y)" + if (swipe) " (el movimiento fue muy corto: se guardó como toque)" else "")
            }
        }
    }

    private fun addManual() = ask("Coordenadas X,Y en píxeles de pantalla") { t ->
        val m = Regex("^\\s*(-?\\d+)\\s*[,;\\s]\\s*(-?\\d+)\\s*$").find(t) ?: throw IllegalArgumentException("Formato: X,Y")
        val (x, y) = m.destructured
        profile.points += Point(profile.nextPointName(), x.toInt(), y.toInt()); profile.renumber(); store.save(profile); refreshPoints()
    }

    private fun editPoint(pt: Point) {
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16), 0, dp(16), 0) }
        fun f(hint: String, v: String, num: Boolean) = EditText(this).apply {
            this.hint = hint; setText(v); if (num) inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_SIGNED
        }.also { box.addView(TextView(this).apply { text = hint }); box.addView(it) }
        val name = f("Nombre", pt.name, false); val x = f("X (px)", pt.x.toString(), true); val y = f("Y (px)", pt.y.toString(), true)
        val delay = f("Retardo propio en ms (vacío = intervalo del perfil)", if (pt.delayMs < 0) "" else pt.delayMs.toString(), true)
        box.addView(TextView(this).apply { text = "Acción" })
        val act = Spinner(this).apply {
            adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_spinner_dropdown_item, listOf("Toque (tipo del perfil)", "Deslizar"))
            setSelection(if (pt.isSwipe) 1 else 0)
        }.also { box.addView(it) }
        val swipeBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }.also { box.addView(it) }
        fun g(hint: String, v: String) = EditText(this).apply {
            this.hint = hint; setText(v); inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_SIGNED
        }.also { swipeBox.addView(TextView(this).apply { text = hint }); swipeBox.addView(it) }
        val ex = g("Fin X (px)", (if (pt.isSwipe) pt.endX else pt.x).toString())
        val ey = g("Fin Y (px)", (if (pt.isSwipe) pt.endY else pt.y - 600).toString())
        val sms = g("Duración del deslizamiento (ms, 50-5000)", pt.swipeMs.toString())
        val dist = g("Distancia para las flechas (px)", "600")
        swipeBox.addView(LinearLayout(this).apply {
            for ((label, ddx, ddy) in listOf(Triple("↑", 0, -1), Triple("↓", 0, 1), Triple("←", -1, 0), Triple("→", 1, 0))) {
                addView(Button(this@MainActivity).apply {
                    text = label; contentDescription = "Dirección $label"
                    setOnClickListener {
                        val d = dist.text.toString().toIntOrNull() ?: 600
                        val sx = x.text.toString().toIntOrNull() ?: pt.x; val sy = y.text.toString().toIntOrNull() ?: pt.y
                        ex.setText((sx + ddx * d).toString()); ey.setText((sy + ddy * d).toString())
                    }
                }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            }
        })
        swipeBox.visibility = if (pt.isSwipe) View.VISIBLE else View.GONE
        act.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(p: AdapterView<*>?, v: View?, pos: Int, id: Long) { swipeBox.visibility = if (pos == 1) View.VISIBLE else View.GONE }
            override fun onNothingSelected(p: AdapterView<*>?) = Unit
        }
        val en = CheckBox(this).apply { text = "Activo"; isChecked = pt.enabled }.also { box.addView(it) }
        val actions = listOf("Duplicar", "Subir", "Bajar", "Probar posición (sin tocar)", "Eliminar")
        AlertDialog.Builder(this).setTitle("Punto ${pt.order}").setView(ScrollView(this).apply { addView(box) })
            .setPositiveButton("Guardar") { _, _ -> guard {
                require(Validation.validName(name.text.toString())) { "Nombre inválido." }
                pt.name = name.text.toString().trim(); pt.x = x.text.toString().toInt(); pt.y = y.text.toString().toInt()
                pt.delayMs = if (delay.text.isBlank()) -1 else Validation.parseMs(delay.text.toString(), 0, 86_400_000)?.toInt() ?: throw IllegalArgumentException("Retardo inválido.")
                if (act.selectedItemPosition == 1) {
                    val ms = sms.text.toString().toIntOrNull()?.takeIf { it in 50..5000 } ?: throw IllegalArgumentException("Duración del deslizamiento: 50 - 5000 ms.")
                    val fx = ex.text.toString().toIntOrNull() ?: throw IllegalArgumentException("Fin X inválido.")
                    val fy = ey.text.toString().toIntOrNull() ?: throw IllegalArgumentException("Fin Y inválido.")
                    pt.action = "Swipe"; pt.endX = fx; pt.endY = fy; pt.swipeMs = ms
                } else pt.action = "Click"
                pt.enabled = en.isChecked; store.save(profile); refreshPoints()
            } }
            .setNeutralButton("Más…") { _, _ ->
                AlertDialog.Builder(this).setItems(actions.toTypedArray()) { _, i -> guard { pointAction(pt, i) } }.show()
            }
            .setNegativeButton("Cancelar", null).show()
    }

    private fun pointAction(pt: Point, i: Int) {
        val list = profile.points; val idx = list.indexOf(pt)
        when (i) {
            0 -> list.add(idx + 1, pt.copy(name = pt.name.take(52) + " (copia)", id = java.util.UUID.randomUUID().toString()))
            1 -> if (idx > 0) java.util.Collections.swap(list, idx, idx - 1)
            2 -> if (idx < list.size - 1) java.util.Collections.swap(list, idx, idx + 1)
            3 -> { (svc ?: throw IllegalStateException("Active el servicio de accesibilidad.")).showMarker(pt.x, pt.y); moveTaskToBack(true); return }
            4 -> { confirm("¿Eliminar '${pt.name}'?") { list.remove(pt); profile.renumber(); store.save(profile); refreshPoints() }; return }
        }
        profile.renumber(); store.save(profile); refreshPoints()
    }

    // ------------------------------------------------------------- control
    private fun buildControls() {
        section("Control", FloatingPanel.C_RED)
        liveText = label("")
        row(button("▶ Iniciar") { start(false, false) }, button("Simular") { start(true, false) })
        row(button("Pausar / reanudar") { svc?.engine?.togglePause() }, button("■ Detener") { svc?.engine?.stop("Detenido desde la app") })
        label("También puede controlar todo desde el botón flotante.")
    }

    private fun start(dry: Boolean, confirmed: Boolean) {
        if (!saveFromUi(silent = false)) return
        val s = svc ?: throw IllegalStateException("Active primero el servicio de accesibilidad.")
        when (val r = s.startActive(dry, confirmed)) {
            null -> moveTaskToBack(true)
            "CONFIRMAR_INFINITO" -> confirm("Ejecución sin límite de ciclos, toques ni duración (tope de seguridad: ${store.settings.safetyMaxCycles} ciclos). ¿Continuar?") { start(dry, true) }
            else -> throw IllegalArgumentException(r)
        }
    }

    private fun refreshLive() {
        val s = svc
        serviceText.text = if (s != null) "Servicio de accesibilidad: ACTIVO" else "Servicio de accesibilidad: inactivo (toque ♿ arriba)"
        if (s == null) { liveText.text = ""; return }
        val e = s.engine
        val rem = e.sessionRemainingMs()
        val st = when (e.state) {
            EngineState.IDLE -> "Inactivo"; EngineState.WAITING -> "Espera inicial"; EngineState.RUNNING -> "Ejecutando"
            EngineState.PAUSED -> "En pausa"; EngineState.FINISHED -> "Finalizado"; EngineState.ERROR -> "Error"
        }
        liveText.text = "Estado: $st · Ciclos ${e.cycles.get()} · Toques ${e.clicks.get()} · Transcurrido ${e.activeMs} ms · Restante ${if (rem < 0) "sin límite" else "$rem ms"}" +
            if (!e.isBusy && e.endReason.isNotEmpty()) "\nÚltimo fin: ${e.endReason}" else ""
    }

    // -------------------------------------------------------- configuración
    private fun buildSettings() {
        section("Configuración", FloatingPanel.C_GRAY, open = false)
        settingsHeader = lastHeader!!
        val st = store.settings
        label("Opacidad del botón flotante")
        col.addView(SeekBar(this).apply {
            max = 80; progress = ((st.overlayAlpha - 0.2f) * 100).toInt()
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(b: SeekBar?, v: Int, fromUser: Boolean) { if (fromUser) { st.overlayAlpha = 0.2f + v / 100f; store.saveSettings(); svc?.reloadPanel() } }
                override fun onStartTrackingTouch(b: SeekBar?) = Unit
                override fun onStopTrackingTouch(b: SeekBar?) = Unit
            })
        })
        fun check(t: String, v: Boolean, set: (Boolean) -> Unit) = col.addView(CheckBox(this).apply {
            text = t; isChecked = v; setOnCheckedChangeListener { _, c -> set(c); store.saveSettings(); svc?.reloadPanel() }
        })
        check("Mantener la pantalla encendida mientras el panel está visible", st.keepScreenOn) { st.keepScreenOn = it }
        check("Control con la tecla de volumen (solo con el motor activo)", st.volumeControls) { st.volumeControls = it }
        check("Confirmar ejecución sin límites", st.confirmInfinite) { st.confirmInfinite = it }
        col.addView(button("Tope de seguridad de ciclos: ${st.safetyMaxCycles}") {
            ask("Tope de seguridad de ciclos", st.safetyMaxCycles.toString(), true) {
                st.safetyMaxCycles = Validation.parseMs(it, 1, 1_000_000_000) ?: throw IllegalArgumentException("Entero mayor que 0.")
                store.saveSettings(); recreate()
            }
        })
        col.addView(button("Restaurar configuración predeterminada") { confirm("¿Restaurar la configuración? Los perfiles no se borran.") { store.resetSettings(); recreate() } })
        label("Sin permisos de Internet, almacenamiento, ubicación ni cámara. Datos guardados solo en el área privada de la app.")
    }

    // ------------------------------------------------- exportar / importar
    private fun exportProfile() {
        saveFromUi(silent = true)
        startActivityForResultCompat(Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType("application/json").putExtra(Intent.EXTRA_TITLE, Store.slug(profile.name)), REQ_EXPORT)
    }

    private fun importProfile() = startActivityForResultCompat(
        Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), REQ_IMPORT)

    @Suppress("DEPRECATION")
    private fun startActivityForResultCompat(i: Intent, code: Int) = startActivityForResult(i, code)

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data ?: return
        if (resultCode != RESULT_OK) return
        guard {
            when (requestCode) {
                REQ_EXPORT -> contentResolver.openOutputStream(uri, "wt")!!.use { it.write(profile.toJson().toString(2).toByteArray()) }.also { toast("Perfil exportado") }
                REQ_IMPORT -> {
                    val text = contentResolver.openInputStream(uri)!!.use { it.readBytes().decodeToString() }
                    val bounds = svc?.bounds ?: io.github.oniiniuqrat.autoclicker.core.ScreenBounds { x, y ->
                        val m = resources.displayMetrics; x in 0 until m.widthPixels && y in 0 until m.heightPixels }
                    val (p, disabled) = store.import(text, bounds)
                    selectProfile(p.name); toast("Importado: ${p.name}. Puntos desactivados (fuera de pantalla): $disabled")
                }
            }
        }
    }

    companion object { private const val REQ_EXPORT = 1; private const val REQ_IMPORT = 2 }
}
