package io.github.oniiniuqrat.autoclicker.core

import java.util.concurrent.atomic.AtomicLong

/** Ejecuta físicamente un toque. Debe bloquear hasta completarlo y devolver false si el sistema lo canceló. */
/** Deslizamiento en línea recta de (x1,y1) a (x2,y2) durante ms. */
fun interface Swiper {
    fun swipe(x1: Int, y1: Int, x2: Int, y2: Int, ms: Int): Boolean
}

fun interface Tapper {
    fun tap(x: Int, y: Int, type: TapType, doubleGapMs: Int, holdMs: Int): Boolean
}

/** Comprueba si un punto está dentro de la pantalla actual. */
fun interface ScreenBounds {
    fun contains(x: Int, y: Int): Boolean
}

enum class EngineState { IDLE, WAITING, RUNNING, PAUSED, FINISHED, ERROR }

data class EnginePlan(
    val points: List<Point>,
    val intervalMs: Int,
    val initialDelayMs: Int,
    val tapType: TapType,
    val doubleGapMs: Int,
    val holdMs: Int,
    val maxCycles: Long,
    val maxClicks: Long,
    val maxDurationMs: Long,
    val cyclePauseMs: Int,
    val fixedRate: Boolean,
    val safetyMaxCycles: Long,
    val dryRun: Boolean = false,
    val profileName: String = "",
) {
    val isInfinite get() = maxCycles <= 0 && maxClicks <= 0 && maxDurationMs <= 0

    companion object {
        fun from(p: Profile, safetyMaxCycles: Long, dryRun: Boolean = false) = EnginePlan(
            points = p.points.map { it.copy() }, intervalMs = p.intervalMs,
            initialDelayMs = if (p.startImmediate) 0 else p.initialDelayMs, tapType = p.tapType,
            doubleGapMs = p.doubleGapMs, holdMs = p.holdMs, maxCycles = p.maxCycles, maxClicks = p.maxClicks,
            maxDurationMs = p.maxDurationMs, cyclePauseMs = p.cyclePauseMs, fixedRate = p.fixedRate,
            safetyMaxCycles = safetyMaxCycles, dryRun = dryRun, profileName = p.name,
        )
    }
}

/**
 * Motor en hilo propio. Misma semántica que el motor de escritorio (App/Modules/Engine.cs):
 * reloj monotónico (System.nanoTime) como única referencia, solo se acumula tiempo no pausado,
 * el intervalo empieza al terminar el toque (o cadencia fija sin deriva), sin espera tras el último ciclo.
 */
class ClickEngine(private val tapper: Tapper, private val bounds: ScreenBounds, private val swiper: Swiper = Swiper { _, _, _, _, _ -> false }) {
    @Volatile var state = EngineState.IDLE; private set
    @Volatile var endReason = ""; private set
    @Volatile var lastError = ""; private set
    @Volatile var currentPoint = ""; private set
    @Volatile var remainingMs = 0L; private set
    @Volatile var phaseTotalMs = 0L; private set
    @Volatile var plan: EnginePlan? = null; private set
    val cycles = AtomicLong(0)
    val clicks = AtomicLong(0)
    val skipped = AtomicLong(0)

    @Volatile private var stopRequested = false
    @Volatile private var paused = false
    @Volatile private var activeAccNs = 0L
    @Volatile private var activeStartNs = -1L
    private var thread: Thread? = null

    val isBusy get() = state == EngineState.WAITING || state == EngineState.RUNNING || state == EngineState.PAUSED
    val isPaused get() = paused
    val activeMs: Long get() {
        val s = activeStartNs
        return (activeAccNs + if (s >= 0) System.nanoTime() - s else 0L) / 1_000_000
    }

    /** Tiempo restante estimado de la sesión en ms; -1 = sin límite. */
    fun sessionRemainingMs(): Long {
        val p = plan ?: return -1
        var best = -1L
        if (p.maxDurationMs > 0) best = maxOf(0L, p.maxDurationMs - activeMs)
        val active = p.points.filter { it.enabled }
        if (p.maxCycles > 0 && active.isNotEmpty()) {
            val perCycle = active.sumOf { (if (it.delayMs >= 0) it.delayMs else p.intervalMs).toLong() } + p.cyclePauseMs
            val est = maxOf(0L, (p.maxCycles - cycles.get()) * perCycle)
            best = if (best < 0) est else minOf(best, est)
        }
        return best
    }

    fun validate(p: EnginePlan): List<String> {
        val e = mutableListOf<String>()
        if (p.intervalMs !in 10..86_400_000) e += "Intervalo fuera de rango (10 ms - 24 h)."
        if (p.initialDelayMs !in 0..3_600_000) e += "Espera inicial fuera de rango (0 - 3600000 ms)."
        if (p.doubleGapMs !in 0..2000) e += "Separación de doble toque fuera de rango (0 - 2000 ms)."
        if (p.holdMs !in 1..60_000) e += "Duración del toque largo fuera de rango (1 - 60000 ms)."
        if (p.maxCycles < 0 || p.maxClicks < 0 || p.maxDurationMs < 0 || p.cyclePauseMs < 0) e += "Límites negativos no permitidos."
        if (p.safetyMaxCycles <= 0) e += "El tope de seguridad de ciclos debe ser mayor que 0."
        val active = p.points.filter { it.enabled }
        if (active.isEmpty()) e += "No hay puntos activos."
        active.filterNot { bounds.contains(it.x, it.y) }.forEach { e += "El punto '${it.name}' (${it.x},${it.y}) está fuera de la pantalla." }
        active.filter { it.isSwipe && !bounds.contains(it.endX, it.endY) }.forEach { e += "El fin del deslizamiento de '${it.name}' (${it.endX},${it.endY}) está fuera de la pantalla." }
        active.filter { it.isSwipe && it.swipeMs !in 50..5000 }.forEach { e += "Duración del deslizamiento inválida en '${it.name}' (50 - 5000 ms)." }
        return e
    }

    @Synchronized
    fun start(p: EnginePlan) {
        check(!isBusy) { "El motor ya está en ejecución." }
        val errors = validate(p)
        require(errors.isEmpty()) { errors.joinToString(" ") }
        plan = p
        stopRequested = false; paused = false
        cycles.set(0); clicks.set(0); skipped.set(0)
        endReason = ""; lastError = ""; currentPoint = ""; remainingMs = 0; phaseTotalMs = 0
        activeAccNs = 0; activeStartNs = -1
        state = EngineState.WAITING
        thread = Thread({ run(p) }, "ACv3.ClickEngine").apply { isDaemon = true; priority = Thread.MAX_PRIORITY - 1; start() }
    }

    fun stop(reason: String = "Detenido por el usuario") {
        if (!isBusy) return
        if (endReason.isEmpty()) endReason = reason
        stopRequested = true; paused = false
    }

    fun emergency() { endReason = "Parada de emergencia"; stopRequested = true; paused = false }

    fun togglePause() { if (isBusy) paused = !paused }

    fun setPaused(v: Boolean) { if (isBusy && paused != v) paused = v }

    fun join(timeoutMs: Long): Boolean { val t = thread ?: return true; t.join(timeoutMs); return !t.isAlive }

    private fun activeStart() { if (activeStartNs < 0) activeStartNs = System.nanoTime() }
    private fun activeStop() { val s = activeStartNs; if (s >= 0) { activeAccNs += System.nanoTime() - s; activeStartNs = -1 } }
    private fun durationReached(p: EnginePlan) = p.maxDurationMs > 0 && activeMs >= p.maxDurationMs

    private enum class Wait { DONE, STOPPED, LIMIT }

    private fun waitMs(ms: Double, countsActive: Boolean, p: EnginePlan): Wait {
        phaseTotalMs = ms.toLong()
        var last = System.nanoTime()
        var waited = 0.0
        while (true) {
            if (stopRequested) return Wait.STOPPED
            val now = System.nanoTime()
            val delta = (now - last) / 1_000_000.0
            last = now
            if (paused) { activeStop(); state = EngineState.PAUSED }
            else {
                waited += delta
                if (countsActive) activeStart()
                state = if (countsActive) EngineState.RUNNING else EngineState.WAITING
            }
            val rem = ms - waited
            remainingMs = maxOf(0.0, rem).toLong()
            if (countsActive && durationReached(p)) { if (endReason.isEmpty()) endReason = "Duración máxima alcanzada"; return Wait.LIMIT }
            if (rem <= 0) return Wait.DONE
            when {
                paused || rem > 25 -> Thread.sleep(10)
                rem > 3 -> Thread.sleep(1)
                else -> Thread.yield()
            }
        }
    }

    private fun limitsReached(p: EnginePlan): Boolean {
        if (stopRequested) return true
        if (p.maxCycles > 0 && cycles.get() >= p.maxCycles) { endReason = "Ciclos completados"; return true }
        if (p.maxClicks > 0 && clicks.get() >= p.maxClicks) { endReason = "Cantidad de toques alcanzada"; return true }
        if (durationReached(p)) { endReason = "Duración máxima alcanzada"; return true }
        if (cycles.get() >= p.safetyMaxCycles) { endReason = "Límite de seguridad de ciclos alcanzado"; return true }
        return false
    }

    private fun run(p: EnginePlan) {
        val pts = p.points.filter { it.enabled }.sortedBy { it.order }
        var failures = 0
        try {
            if (p.initialDelayMs > 0 && waitMs(p.initialDelayMs.toDouble(), false, p) != Wait.DONE) return
            state = EngineState.RUNNING
            activeStart()
            var nextAt = -1.0
            var idx = 0
            while (!limitsReached(p)) {
                val pt = pts[idx]
                currentPoint = pt.name
                if (!bounds.contains(pt.x, pt.y) || (pt.isSwipe && !bounds.contains(pt.endX, pt.endY))) { endReason = "Punto fuera de la pantalla (¿giró el dispositivo?)"; break }
                val count = if (pt.isSwipe) 1L else if (p.tapType == TapType.DOUBLE) 2L else 1L
                if (p.dryRun) {
                    clicks.addAndGet(count)
                } else if (if (pt.isSwipe) swiper.swipe(pt.x, pt.y, pt.endX, pt.endY, pt.swipeMs) else tapper.tap(pt.x, pt.y, p.tapType, p.doubleGapMs, p.holdMs)) {
                    failures = 0
                    clicks.addAndGet(count)
                } else {
                    skipped.incrementAndGet()
                    if (++failures >= 3) { endReason = "El sistema canceló 3 toques seguidos"; break }
                }
                idx++
                if (idx >= pts.size) { idx = 0; cycles.incrementAndGet() }
                if (limitsReached(p)) break
                var wait = (if (pt.delayMs >= 0) pt.delayMs else p.intervalMs).toDouble()
                if (idx == 0 && p.cyclePauseMs > 0) wait += p.cyclePauseMs
                if (p.fixedRate) {
                    val now = activeMs.toDouble()
                    if (nextAt < 0) nextAt = now
                    nextAt += wait
                    var target = nextAt - now
                    if (target < 0) { if (-target > wait) nextAt = now; target = 0.0 }
                    wait = target
                }
                if (wait > 0 && waitMs(wait, true, p) != Wait.DONE) break
            }
        } catch (t: Throwable) {
            lastError = t.message ?: t.javaClass.simpleName
            endReason = "Error: $lastError"
            state = EngineState.ERROR
        } finally {
            activeStop()
            remainingMs = 0
            if (endReason.isEmpty()) endReason = if (stopRequested) "Detenido por el usuario" else "Finalizado"
            if (state != EngineState.ERROR) state = EngineState.FINISHED
        }
    }
}
