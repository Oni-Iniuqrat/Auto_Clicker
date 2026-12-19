package io.github.oniiniuqrat.autoclicker.core

import org.json.JSONObject
import java.io.File
import java.text.Normalizer
import java.util.UUID

/** Configuración general (todos los tiempos en ms). */
data class Settings(
    var activeProfile: String = "Pruebas",
    var overlayAlpha: Float = 0.75f,
    var keepScreenOn: Boolean = true,
    var volumeControls: Boolean = true,
    var floatingAlways: Boolean = false,
    var helpShown: Boolean = false,
    var safetyMaxCycles: Long = 1_000_000,
    var confirmInfinite: Boolean = true,
) {
    fun toJson(): JSONObject = JSONObject().put("ActiveProfile", activeProfile).put("OverlayAlpha", overlayAlpha.toDouble())
        .put("KeepScreenOn", keepScreenOn).put("VolumeControls", volumeControls)
        .put("FloatingAlways", floatingAlways).put("HelpShown", helpShown)
        .put("SafetyMaxCycles", safetyMaxCycles).put("ConfirmInfinite", confirmInfinite)

    companion object {
        fun fromJson(o: JSONObject) = Settings(
            activeProfile = o.optString("ActiveProfile", "Pruebas").ifBlank { "Pruebas" },
            overlayAlpha = o.optDouble("OverlayAlpha", 0.75).toFloat().coerceIn(0.2f, 1f),
            keepScreenOn = o.optBoolean("KeepScreenOn", true),
            volumeControls = o.optBoolean("VolumeControls", true),
            floatingAlways = o.optBoolean("FloatingAlways", false),
            helpShown = o.optBoolean("HelpShown", false),
            safetyMaxCycles = o.optLong("SafetyMaxCycles", 1_000_000).coerceIn(1, 1_000_000_000),
            confirmInfinite = o.optBoolean("ConfirmInfinite", true),
        )
    }
}

/**
 * Almacén en el área privada de la app (Capa 4): ningún otro proceso puede leerla y no requiere permisos.
 * Escritura atómica: archivo temporal + renombrado.
 */
class Store(baseDir: File) {
    private val profilesDir = File(baseDir, "profiles").apply { mkdirs() }
    private val settingsFile = File(baseDir, "settings.json")
    var settings: Settings = load()
        private set

    private fun load(): Settings = try {
        if (settingsFile.exists()) Settings.fromJson(JSONObject(settingsFile.readText())) else Settings()
    } catch (e: Exception) {
        settingsFile.renameTo(File(settingsFile.path + ".corrupto-" + System.currentTimeMillis()))
        Settings()
    }

    fun saveSettings() = atomicWrite(settingsFile, settings.toJson().toString(2))

    fun resetSettings() { settings = Settings(); saveSettings() }

    private fun atomicWrite(f: File, text: String) {
        val tmp = File(f.path + ".tmp")
        tmp.writeText(text)
        if (!tmp.renameTo(f)) { f.delete(); check(tmp.renameTo(f)) { "No se pudo guardar ${f.name}" } }
    }

    private fun fileFor(name: String) = File(profilesDir, slug(name))

    fun list(): List<String> = (profilesDir.listFiles { f -> f.name.endsWith(".json") } ?: emptyArray())
        .mapNotNull { f -> runCatching { JSONObject(f.readText()).getString("Name") }.getOrNull() }
        .sortedBy { it.lowercase() }

    fun exists(name: String) = fileFor(name).exists() || list().any { it.equals(name, true) }

    fun load(name: String): Profile {
        val f = fileFor(name).takeIf { it.exists() }
            ?: profilesDir.listFiles()?.firstOrNull { runCatching { JSONObject(it.readText()).getString("Name").equals(name, true) }.getOrDefault(false) }
            ?: throw NoSuchElementException("Perfil no encontrado: $name")
        return Profile.fromJson(JSONObject(f.readText()))
    }

    fun save(p: Profile) {
        val json = p.toJson()
        val errors = Validation.profileErrors(json)
        require(errors.isEmpty()) { "No se guarda un perfil inválido: " + errors.joinToString(" ") }
        atomicWrite(fileFor(p.name), json.toString(2))
    }

    fun create(name: String): Profile {
        require(Validation.validName(name)) { "Nombre inválido." }
        require(!exists(name)) { "Ya existe un perfil llamado '$name'." }
        return Profile(name.trim()).also { save(it) }
    }

    fun rename(old: String, new: String): Profile {
        require(Validation.validName(new)) { "Nombre inválido." }
        require(old.equals(new, true) || !exists(new)) { "Ya existe un perfil llamado '$new'." }
        val p = load(old)
        val oldFile = fileFor(p.name)
        p.name = new.trim()
        save(p)
        if (oldFile != fileFor(p.name)) oldFile.delete()
        if (settings.activeProfile.equals(old, true)) { settings.activeProfile = p.name; saveSettings() }
        return p
    }

    fun duplicate(name: String): Profile {
        val p = load(name)
        p.name = uniqueName("${name.take(52)} (copia)")
        p.id = UUID.randomUUID().toString()
        p.points.forEach { it.id = UUID.randomUUID().toString() }
        save(p)
        return p
    }

    fun delete(name: String) {
        fileFor(name).delete()
        if (list().isEmpty()) create("Pruebas")
        if (settings.activeProfile.equals(name, true)) { settings.activeProfile = list().first(); saveSettings() }
    }

    fun uniqueName(base: String): String {
        val b = base.take(54)
        var c = b; var i = 2
        while (exists(c)) c = "$b ${i++}"
        return c
    }

    /** Importa y valida. Los puntos fuera de la pantalla actual quedan desactivados. Devuelve (perfil, desactivados). */
    fun import(text: String, bounds: ScreenBounds): Pair<Profile, Int> {
        require(text.length <= 2 * 1024 * 1024) { "El archivo supera 2 MB; no parece un perfil." }
        val p = Profile.fromJson(JSONObject(text))
        if (exists(p.name)) p.name = uniqueName("${p.name} (importado)")
        p.id = UUID.randomUUID().toString()
        var disabled = 0
        p.points.forEach { if (it.enabled && !bounds.contains(it.x, it.y)) { it.enabled = false; disabled++ } }
        save(p)
        return p to disabled
    }

    fun ensureProfiles(): Profile {
        if (list().isEmpty()) {
            create("Trabajo"); create("Navegacion")
            save(Profile("Pruebas", intervalMs = 1000, maxCycles = 5, description = "Perfil seguro para validar: 5 ciclos de 1000 ms."))
        }
        return runCatching { load(settings.activeProfile) }.getOrElse {
            load(list().first()).also { settings.activeProfile = it.name; saveSettings() }
        }
    }

    companion object {
        fun slug(name: String): String {
            val n = Normalizer.normalize(name, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "")
            val s = buildString {
                for (c in n) when {
                    c.isLetterOrDigit() || c == '-' || c == '_' -> append(c.lowercaseChar())
                    c == ' ' || c == '.' -> append('-')
                }
            }.trim('-')
            return (s.ifEmpty { "perfil" }) + ".json"
        }
    }
}
