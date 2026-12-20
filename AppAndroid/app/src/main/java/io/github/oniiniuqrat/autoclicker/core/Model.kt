package io.github.oniiniuqrat.autoclicker.core

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * Modelo de datos compatible con shared/profile.schema.json (SchemaVersion 3).
 * En Android todos los tiempos se manejan y muestran en milisegundos.
 * "Button" se conserva por compatibilidad; en Android el tipo de toque es TapType.
 */
enum class TapType { SINGLE, DOUBLE, LONG }

data class Point(
    var name: String,
    var x: Int,
    var y: Int,
    var enabled: Boolean = true,
    var order: Int = 0,
    var delayMs: Int = -1,
    var id: String = UUID.randomUUID().toString(),
    /** "Click" (toque del perfil) o "Swipe" (deslizar desde x,y hasta endX,endY en swipeMs). */
    var action: String = "Click",
    var endX: Int = 0,
    var endY: Int = 0,
    var swipeMs: Int = 300,
) {
    val isSwipe get() = action == "Swipe"

    fun toJson(): JSONObject = JSONObject()
        .put("Id", id).put("Name", name).put("X", x).put("Y", y)
        .put("Enabled", enabled).put("Order", order).put("DelayMs", delayMs).put("Action", action)
        .apply { if (isSwipe) put("EndX", endX).put("EndY", endY).put("SwipeMs", swipeMs) }
}

data class Profile(
    var name: String,
    var intervalMs: Int = 1000,
    var initialDelayMs: Int = 3000,
    var startImmediate: Boolean = false,
    var tapType: TapType = TapType.SINGLE,
    var doubleGapMs: Int = 80,
    var holdMs: Int = 600,
    var maxCycles: Long = 0,
    var maxClicks: Long = 0,
    var maxDurationMs: Long = 0,
    var cyclePauseMs: Int = 0,
    var fixedRate: Boolean = false,
    var description: String = "",
    val points: MutableList<Point> = mutableListOf(),
    var id: String = UUID.randomUUID().toString(),
) {
    fun renumber() = points.forEachIndexed { i, p -> p.order = i + 1 }

    fun nextPointName(): String {
        val names = points.map { it.name }.toSet()
        var n = points.size + 1
        while ("Punto $n" in names) n++
        return "Punto $n"
    }

    fun toJson(): JSONObject {
        renumber()
        return JSONObject()
            .put("SchemaVersion", 3).put("Id", id).put("Name", name).put("Description", description)
            .put("IntervalMs", intervalMs).put("InitialDelayMs", initialDelayMs)
            .put("StartMode", if (startImmediate) "Immediate" else "Delayed")
            .put("Button", "Left")
            .put("DoubleClick", tapType == TapType.DOUBLE).put("DoubleClickGapMs", doubleGapMs)
            .put("TapType", tapType.name).put("HoldMs", holdMs)
            .put("MaxCycles", maxCycles).put("MaxClicks", maxClicks)
            .put("MaxDurationSec", (maxDurationMs + 999) / 1000).put("MaxDurationMs", maxDurationMs)
            .put("CyclePauseMs", cyclePauseMs)
            .put("TimingMode", if (fixedRate) "FixedRate" else "AfterClick")
            .put("Points", JSONArray().apply { points.forEach { put(it.toJson()) } })
            .put("Generator", "AutoClicker Secure Portable 3.0.0 (Android)")
    }

    companion object {
        /** Valida y convierte. Lanza IllegalArgumentException con todos los errores. */
        fun fromJson(o: JSONObject): Profile {
            val errors = Validation.profileErrors(o)
            require(errors.isEmpty()) { "Perfil inválido: " + errors.joinToString(" ") }
            val tap = when {
                o.has("TapType") -> TapType.valueOf(o.getString("TapType"))
                o.optBoolean("DoubleClick", false) -> TapType.DOUBLE
                else -> TapType.SINGLE
            }
            val durMs = if (o.has("MaxDurationMs")) o.getLong("MaxDurationMs") else o.optLong("MaxDurationSec", 0) * 1000
            val p = Profile(
                name = o.getString("Name").trim(),
                intervalMs = o.getInt("IntervalMs"),
                initialDelayMs = o.optInt("InitialDelayMs", 0),
                startImmediate = o.optString("StartMode", "Delayed") == "Immediate",
                tapType = tap,
                doubleGapMs = o.optInt("DoubleClickGapMs", 80),
                holdMs = o.optInt("HoldMs", 600),
                maxCycles = o.optLong("MaxCycles", 0),
                maxClicks = o.optLong("MaxClicks", 0),
                maxDurationMs = durMs,
                cyclePauseMs = o.optInt("CyclePauseMs", 0),
                fixedRate = o.optString("TimingMode", "AfterClick") == "FixedRate",
                description = o.optString("Description", ""),
                id = o.optString("Id").ifBlank { UUID.randomUUID().toString() },
            )
            val arr = o.optJSONArray("Points") ?: JSONArray()
            val pts = (0 until arr.length()).map { arr.getJSONObject(it) }.sortedBy { it.optInt("Order", 0) }
            for (j in pts) {
                p.points += Point(
                    name = j.getString("Name"), x = j.getInt("X"), y = j.getInt("Y"),
                    enabled = j.optBoolean("Enabled", true), delayMs = j.optInt("DelayMs", -1),
                    id = j.optString("Id").ifBlank { UUID.randomUUID().toString() },
                    action = if (j.optString("Action", "Click") == "Swipe") "Swipe" else "Click",
                    endX = j.optInt("EndX", j.getInt("X")), endY = j.optInt("EndY", j.getInt("Y")),
                    swipeMs = j.optInt("SwipeMs", 300),
                )
            }
            p.renumber()
            return p
        }
    }
}

/**
 * Convierte acciones grabadas (x1, y1, t1, x2, y2, t2; t en ms) en puntos: más de 20 px entre tocar y soltar es un
 * deslizamiento (conserva su duración, 50-5000 ms); si no, un toque. El tiempo hasta la acción siguiente se guarda
 * como retardo propio del punto (el motor espera ese tiempo tras la acción); el último usa el intervalo del perfil.
 */
fun macroToPoints(events: List<LongArray>, name: (Int) -> String): List<Point> = events.mapIndexed { i, e ->
    Point(name(i), e[0].toInt(), e[1].toInt()).apply {
        if (kotlin.math.abs(e[3] - e[0]) > 20 || kotlin.math.abs(e[4] - e[1]) > 20) {
            action = "Swipe"; endX = e[3].toInt(); endY = e[4].toInt(); swipeMs = (e[5] - e[2]).toInt().coerceIn(50, 5000)
        }
        if (i + 1 < events.size) delayMs = (events[i + 1][2] - e[5]).coerceIn(0, 86_400_000).toInt()
    }
}

object Validation {
    private val INVALID = "\\/:*?\"<>|".toSet()

    fun validName(n: String?): Boolean =
        n != null && n.isNotBlank() && n.length <= 60 && n.none { it in INVALID || it == '\u0000' } && n.trim() !in setOf(".", "..")

    /** Entero en milisegundos (solo dígitos). Devuelve null si es inválido o está fuera de rango. */
    fun parseMs(text: String?, min: Long, max: Long): Long? {
        val t = text?.trim() ?: return null
        if (t.isEmpty() || !t.all { it.isDigit() } || t.length > 12) return null
        val v = t.toLong()
        return if (v in min..max) v else null
    }

    private fun intIn(o: JSONObject, key: String, def: Long?, min: Long, max: Long): Boolean {
        if (!o.has(key)) return def != null
        val v = o.opt(key)
        if (v is Boolean) return false
        val n = when (v) {
            is Number -> if (v.toDouble() % 1.0 == 0.0) v.toLong() else return false
            is String -> v.trim().toLongOrNull() ?: return false
            else -> return false
        }
        return n in min..max
    }

    fun profileErrors(o: JSONObject): List<String> {
        val e = mutableListOf<String>()
        if (!validName(o.optString("Name", null))) e += "Nombre de perfil inválido."
        if (!intIn(o, "SchemaVersion", 3, 1, 3)) e += "SchemaVersion no soportado."
        if (!intIn(o, "IntervalMs", null, 10, 86_400_000)) e += "IntervalMs fuera de rango (10 - 86400000)."
        if (!intIn(o, "InitialDelayMs", 0, 0, 3_600_000)) e += "InitialDelayMs fuera de rango."
        if (!intIn(o, "DoubleClickGapMs", 80, 0, 2000)) e += "DoubleClickGapMs fuera de rango."
        if (!intIn(o, "HoldMs", 600, 1, 60_000)) e += "HoldMs fuera de rango (1 - 60000)."
        for (k in listOf("MaxCycles", "MaxClicks", "MaxDurationSec", "CyclePauseMs", "MaxDurationMs"))
            if (!intIn(o, k, 0, 0, 1_000_000_000_000)) e += "$k fuera de rango."
        if (o.has("TapType") && o.optString("TapType") !in TapType.values().map { it.name }) e += "TapType inválido."
        if (o.optString("TimingMode", "AfterClick") !in setOf("AfterClick", "FixedRate")) e += "TimingMode inválido."
        if (o.optString("StartMode", "Delayed") !in setOf("Immediate", "Delayed")) e += "StartMode inválido."
        if (o.has("DoubleClick") && o.opt("DoubleClick") !is Boolean) e += "DoubleClick debe ser booleano."
        val arr = o.optJSONArray("Points")
        if (o.has("Points") && arr == null) e += "Points debe ser una lista."
        if (arr != null) {
            if (arr.length() > 500) e += "Demasiados puntos (máximo 500)."
            val ids = HashSet<String>()
            for (i in 0 until arr.length()) {
                val p = arr.optJSONObject(i)
                if (p == null) { e += "Punto #${i + 1} inválido."; continue }
                if (!validName(p.optString("Name", null))) e += "Punto #${i + 1}: nombre inválido."
                if (!intIn(p, "X", null, -100_000, 100_000) || !intIn(p, "Y", null, -100_000, 100_000)) e += "Punto #${i + 1}: coordenadas inválidas."
                if (!intIn(p, "DelayMs", -1, -1, 86_400_000)) e += "Punto #${i + 1}: DelayMs inválido."
                when (p.optString("Action", "Click")) {
                    "Click" -> Unit
                    "Swipe" -> {
                        if (!intIn(p, "EndX", null, -100_000, 100_000) || !intIn(p, "EndY", null, -100_000, 100_000)) e += "Punto #${i + 1}: EndX/EndY inválidos."
                        if (!intIn(p, "SwipeMs", 300, 50, 5000)) e += "Punto #${i + 1}: SwipeMs fuera de rango (50 - 5000)."
                    }
                    else -> e += "Punto #${i + 1}: Action debe ser Click o Swipe."
                }
                if (p.has("Enabled") && p.opt("Enabled") !is Boolean) e += "Punto #${i + 1}: Enabled debe ser booleano."
                val id = p.optString("Id")
                if (id.isNotEmpty() && !ids.add(id)) e += "Punto #${i + 1}: Id duplicado."
            }
        }
        return e
    }
}
