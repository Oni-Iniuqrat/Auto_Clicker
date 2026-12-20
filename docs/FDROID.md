# Solicitud de inclusión en F‑Droid

Estado de los requisitos mínimos de F‑Droid para AutoClicker Secure (Android), con la evidencia de cada uno.

| Requisito | Estado | Evidencia |
|---|---|---|
| 6 meses de mantenimiento | ⚠️ **No se cumple todavía**: el repositorio es público desde el 2026‑12‑17. Se solicita una excepción (texto abajo) o se espera hasta el **2027‑06‑17**. | Historial de commits, CI y versiones |
| Fastlane (descripción, resumen, capturas, icono) | ✅ | `fastlane/metadata/android/en-US/`: `title.txt`, `short_description.txt`, `full_description.txt`, `images/icon.png`, `images/phoneScreenshots/1-4`, `changelogs/<versionCode>.txt` (también `es-ES`) |
| Información en inglés (en‑US) | ✅ | La misma carpeta `en-US`; las capturas se generan en el emulador con la prueba `ScreenshotTest` |
| Compilación reproducible | ✅ | Trabajo *Compilación reproducible* de la CI de Android: dos compilaciones independientes (rutas, zona horaria y momento distintos, sin caché) dan APK **idénticos byte a byte**. Sin dependencias en tiempo de ejecución, `dependenciesInfo` desactivado y versiones fijas de Gradle 8.13, AGP 8.13.2 y Kotlin 2.2.20. Metadatos `Binaries` y `AllowedAPKSigningKeys` |
| Sistema de reporte de errores y contacto | ✅ | Issues de GitHub con plantillas (error, mejora, accesibilidad), aviso privado de seguridad (`SECURITY.md`), `CODE_OF_CONDUCT.md` y la sección *Contacto* del README |

## Pasos

1. Cuenta gratuita en gitlab.com → *Fork* de `fdroid/fdroiddata`.
2. En el fork: `metadata/io.github.oniiniuqrat.autoclicker.yml` con el contenido de
   [`AppAndroid/fdroid/io.github.oniiniuqrat.autoclicker.yml`](../AppAndroid/fdroid/io.github.oniiniuqrat.autoclicker.yml).
3. *Merge request* hacia `fdroid/fdroiddata` con el título **New app: AutoClicker Secure** y la descripción de abajo.
4. Responder a la compilación de prueba del robot y a los revisores.

## Descripción sugerida para la merge request (en inglés)

```
New app: AutoClicker Secure (io.github.oniiniuqrat.autoclicker)

* I am the author (Oni-Iniuqrat). License: MIT. Source: https://github.com/Oni-Iniuqrat/Auto_Clicker
* No network access, no permissions declared in the manifest, no trackers, no ads,
  no runtime dependencies (Android framework only).
* It uses an AccessibilityService only to dispatch the taps and swipes the user configures
  (canRetrieveWindowContent=false); this is stated in the description.
* Fastlane metadata (en-US, es-ES) with screenshots is in the repository root.
* Reproducible builds: CI builds the release APK twice independently and gets byte-identical
  outputs; the upstream APK is signed and published on GitHub Releases (Binaries +
  AllowedAPKSigningKeys are set).

About the 6-month activity requirement: the repository became public on 2026-12-17. I kindly ask
for an exception: the project is feature-complete for its scope, has signed releases, CI on
Windows, Linux, macOS and an Android emulator (real taps, swipes and macro recording), a
security-focused design (no network, no permissions) and an issue tracker with templates.
If an exception is not possible, I am happy to keep this MR open until 2027-06-17.
```
