# Publicar una versión

Guía para el mantenedor. Las claves y contraseñas **solo** las maneja el mantenedor: nunca van al repositorio, al chat
ni a un *issue*.

## 1. Firma definitiva del APK (una sola vez)

Siga la sección 4 de [AppAndroid/README.md](../AppAndroid/README.md#4-firma-del-apk): genere `autoclicker-release.jks`
con `keytool`, guarde dos copias de seguridad y cree en GitHub los cuatro secretos (`AC_KEYSTORE_B64`,
`AC_KEYSTORE_PASSWORD`, `AC_KEY_ALIAS`, `AC_KEY_PASSWORD`). Para comprobarlo, ejecute *Actions → Android → Run workflow*:
el artefacto debe llamarse `…-Android-definitiva.apk`.

## 2. Preparar la versión

1. `VERSION`, `App/Modules/Core.ps1` (`$script:AcVersion`), `Core-Py/autoclicker/__init__.py` y
   `AppAndroid/app/build.gradle.kts` (`versionName`, y `versionCode` = mayor·100 + menor·10 + parche) con el mismo número.
2. `CHANGELOG.md`: mover lo de *Sin publicar* a `## [X.Y.Z] - AAAA-MM-DD`.
3. `fastlane/metadata/android/{es-ES,en-US}/changelogs/<versionCode>.txt` (máximo 500 caracteres).
4. Confirmar que la CI de `main` está en verde (CI, Android, Seguridad).

## 3. Borrador de versión

**Opción A (sin consola):** *Actions → Publicación → Run workflow*, escriba la versión (p. ej. `3.1.0`) y pulse
*Run workflow*. El flujo crea la etiqueta `vX.Y.Z` en ese commit antes del borrador.

**Opción B (solicitud por commit):** escriba la versión en `.github/release-request.txt` (p. ej. `3.1.0`) y súbalo a
`main`. El flujo verifica, construye, **crea la etiqueta** `vX.Y.Z` y deja el borrador.

**Opción C (con git):**

```bash
git tag -a vX.Y.Z -m "AutoClicker Secure Portable X.Y.Z"
git push origin vX.Y.Z
```

En ambos casos el flujo **Publicación** comprueba que la versión coincide con `VERSION` y que el CHANGELOG tiene la
sección. Después construye y verifica los paquetes en Windows, Linux y Android (los de macOS se arman en Linux) y crea un
**borrador** en *Releases* con todos los archivos, `SHA256SUMS` y la huella del certificado del APK. Si falta la firma
definitiva, el flujo se detiene sin publicar nada.

## 4. Revisar y publicar

Abra *Releases → borrador*, revise los archivos y las notas, y pulse **Publish release**.

## 5. F‑Droid (después de publicar la etiqueta)

Siga la sección 5 de [AppAndroid/README.md](../AppAndroid/README.md#5-publicar-en-fdroid) con la plantilla
`AppAndroid/fdroid/io.github.oniiniuqrat.autoclicker.yml`, ya actualizada con la versión y la etiqueta. En las versiones
siguientes F‑Droid detecta solo las etiquetas nuevas (`UpdateCheckMode: Tags`).
