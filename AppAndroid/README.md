# AppAndroid — AutoClicker Secure Portable v3.0 para Android

Android 8.0 (API 26) a Android 16 (API 36) · probado en emulador Android 13 · MIUI 10–14 y HyperOS · **sin root**.

**Sin permisos invasivos:** el APK no declara ningún `<uses-permission>`: ni Internet, almacenamiento, ubicación, cámara ni
notificaciones. Solo usa el **servicio de accesibilidad**, que activa usted en Ajustes. La CI bloquea cualquier compilación que
añada un permiso.

## 1. Instalación

1. Descargue `AutoClicker-Secure-3.0.0-Android-*.apk` y su archivo `.sha256` desde *Releases* (o desde el artefacto de CI).
2. Compruebe la huella (opcional, recomendado): en un PC `sha256sum -c AutoClicker-Secure-3.0.0-Android-*.apk.sha256`.
3. Instálelo en el teléfono (permita "Instalar apps desconocidas" para el explorador de archivos o el navegador que use).

## 2. Activar el servicio (una sola vez)

| Paso | Dónde |
|---|---|
| 1. Accesibilidad | Ajustes → Accesibilidad → Apps descargadas → **AutoClicker Secure** → activar |
| 2. Android 13+: si el interruptor aparece bloqueado | Ajustes → Apps → AutoClicker Secure → menú **⋮** → **Permitir ajustes restringidos**, y repita el paso 1 |
| 3. MIUI / HyperOS (para que el sistema no lo detenga) | Ajustes → Apps → AutoClicker Secure → **Inicio automático**: activado · **Ahorro de batería**: Sin restricciones · **Otros permisos** → "Mostrar ventanas emergentes mientras se ejecuta en segundo plano" |
| 4. MIUI: bloquear en Recientes | Abra Recientes, mantenga pulsada la tarjeta de la app y toque el **candado** |

La app tiene el botón **"Guía Android 13 / MIUI"** con estos mismos pasos.

## 3. Uso paso a paso

1. Abra la app → **Perfil**: elija *Pruebas* (5 ciclos de 1000 ms) para la primera prueba.
2. **Puntos → Capturar tocando la pantalla**: la app se oculta; toque el lugar deseado. El toque de captura **no** llega a la
   app de abajo. También puede usar **Agregar manual** (X,Y en píxeles).
3. **Deslizar**: con **Capturar deslizamiento** deslice el dedo como quiere que se repita; la app guarda el inicio, el fin
   y la duración. También puede abrir un punto, elegir **Acción → Deslizar** y usar las flechas ↑ ↓ ← → con una distancia
   en px, o escribir el fin X,Y y la duración (50–5000 ms). En la lista se muestra la flecha, el fin y la duración.
3. **Capturar macro**: graba en orden sus toques y deslizamientos con el tiempo entre ellos. Una capa azul cubre la
   pantalla mientras graba, así que los gestos **no** llegan a la app de abajo: grabe sobre la pantalla tal como debe estar.
   **✓ Terminar y guardar** crea un punto por acción; la pausa hasta la siguiente queda como su retardo propio.
3. Toque un punto de la lista para editar nombre, coordenadas, retardo propio (ms) o activarlo/desactivarlo. En **Más…**:
   duplicar, subir, bajar, **probar posición** (muestra una cruz roja sin tocar) y eliminar.
4. **Ejecución** (todo en milisegundos): intervalo, espera inicial o inicio inmediato, tipo de toque (sencillo, doble, largo),
   separación del doble toque, duración del toque largo, ciclos, toques, duración máxima, pausa entre ciclos y cadencia fija.
5. Pulse **Simular** (recorre los puntos sin tocar) y después **▶ Iniciar**.

### Durante la ejecución

- **Botón flotante** (estilo AnyDesk): aparece **solo al pulsar Iniciar o Simular** y se oculta al terminar. Se arrastra
  **libremente** a cualquier lugar y es semitransparente; muestra el color del estado (azul espera, verde ejecutando, naranja
  pausa). Al tocarlo abre un **menú en semicírculo** hacia el centro de la pantalla: ▶/❚❚ reanudar o pausar, ■ detener,
  ⚠ emergencia, ⤢ abrir la app, y el estado (ciclos, toques, tiempo restante en ms).
- Si un punto queda debajo del botón o de su menú, el toque automático **lo atraviesa** y llega a la app de abajo
  (el botón ignora ese toque: no abre el menú, ni pausa ni detiene la ejecución; lo comprueba la prueba en emulador
  `tapOnFloatingButtonDoesNotInterrupt`).
- El escudo pegado al borde es el **acceso directo de accesibilidad de Android**: lo crea el sistema y la app no puede
  quitarlo. Desactívelo en Ajustes → Accesibilidad → AutoClicker Secure → "Acceso directo" (en MIUI también puede
  arrastrarlo hasta "Ocultar").
- Barra superior de la app: **ⓘ** ayuda, **⚙** configuración, **♿** ajustes de accesibilidad. En Puntos, **🗑** elimina todos
  (con confirmación).
- La pantalla principal usa la misma gama de colores: Perfil (azul), Ejecución (verde), Puntos (naranja), Control (rojo) y
  Configuración (gris). Cada sección se despliega o se contrae tocando su título.
- **Tecla de volumen** (solo con el motor activo y si está habilitado en Configuración):
  - mantener **volumen‑abajo 1 s** → detener;
  - **doble pulsación** de volumen‑abajo → pausar / reanudar;
  - una pulsación normal **sigue bajando el volumen**; volumen‑arriba no se intercepta nunca.
  - El botón de encendido no es accesible para ninguna app (lo reserva Android).
- La **pantalla se mantiene encendida** mientras el panel flotante está visible (desactivable en Configuración).
- Sin límites (ciclos, toques y duración en 0) pide confirmación y se detiene en el **tope de seguridad de ciclos**.

### Perfiles

Nuevo, renombrar, duplicar, eliminar, **exportar** e **importar** JSON (mediante el selector de archivos del sistema, sin permiso
de almacenamiento). El formato es el de Windows, Linux y macOS (`shared/profile.schema.json`): un perfil de PC se puede importar,
pero sus coordenadas son de otra pantalla, así que los puntos que queden fuera se importan **desactivados**.

### Precisión

Android entrega los toques con unos milisegundos de variación; el intervalo mínimo útil es de 50–100 ms. El reloj del motor es
monotónico y no acumula retrasos (igual que en escritorio). Si gira el dispositivo, las coordenadas cambian: el motor se detiene
si un punto queda fuera de la pantalla.

## 4. Firma del APK

| Firma | Quién la hace | Para qué |
|---|---|---|
| **De prueba** | La CI, automáticamente, con una clave temporal (validez 30 días) que se borra al terminar | Probar el APK. El archivo se llama `…-Android-prueba.apk` |
| **Definitiva** | **Usted**, una sola vez, siguiendo estos pasos. Nadie más ve la clave ni las contraseñas | Publicar versiones propias en GitHub Releases. Android solo permite actualizar una app si la nueva versión tiene la **misma** firma |
| **F‑Droid** | F‑Droid, con su propia clave | Si la publica en F‑Droid, ellos compilan y firman |

### Generar la firma definitiva (en su PC, una sola vez)

1. Instale Java (JDK 17 o superior, por ejemplo Eclipse Temurin). Incluye la herramienta `keytool`.
2. Cree la clave (le pedirá una contraseña; use una larga y única):
   ```bash
   keytool -genkeypair -v -keystore autoclicker-release.jks -storetype PKCS12 -alias autoclicker \
     -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Oni-Iniuqrat, O=AutoClicker Secure"
   ```
3. **Haga dos copias de seguridad** del archivo `autoclicker-release.jks` y de la contraseña (por ejemplo, gestor de contraseñas
   + memoria USB cifrada). Si la pierde, no podrá publicar actualizaciones que se instalen sobre la versión anterior.
   **Nunca** la suba al repositorio ni la envíe por chat o correo (el `.gitignore` ya excluye `*.jks`).
4. Convierta la clave a texto base64:
   - Windows (PowerShell): `[Convert]::ToBase64String([IO.File]::ReadAllBytes("autoclicker-release.jks")) | Set-Clipboard`
   - Linux/macOS: `base64 -w0 autoclicker-release.jks` (macOS: `base64 -i autoclicker-release.jks`)
5. En GitHub: repositorio → **Settings → Secrets and variables → Actions → New repository secret**, cree estos 4 secretos:

   | Nombre | Valor |
   |---|---|
   | `AC_KEYSTORE_B64` | el texto base64 del paso 4 |
   | `AC_KEYSTORE_PASSWORD` | contraseña del almacén |
   | `AC_KEY_ALIAS` | `autoclicker` |
   | `AC_KEY_PASSWORD` | contraseña de la clave (con PKCS12 es la misma) |

6. Ejecute el flujo **Actions → Android → Run workflow**. El APK resultante se llamará `…-Android-definitiva.apk`.
7. Anote la **huella del certificado**: en *Actions → Android → (ejecución) → Compilar… → Verificar firma y calcular
   SHA-256*, busque la línea `V3.0 Signer: certificate SHA-256 digest: …` (en versiones antiguas de las herramientas de
   Android aparece como `Signer #1 certificate SHA-256 digest`). La huella es pública: permite comprobar que el APK es suyo.

**Huella oficial del certificado de AutoClicker Secure (SHA-256):**

```
2d75ee6ed79006063e2175ff043a2def14be649ac8c0d21679ebe622a17104b5
```

Un APK descargado de GitHub Releases se comprueba con `apksigner verify --print-certs AutoClicker-Secure-*-Android.apk`:
la huella SHA-256 debe coincidir. Los APK de F‑Droid llevan la firma de F‑Droid, que es distinta.

Los secretos de GitHub están cifrados, no aparecen en los registros y no se exponen a *pull requests* de terceros. La CI borra
el archivo de clave temporal al terminar cada ejecución.

## 5. Publicar en F‑Droid

F‑Droid no requiere cuenta de desarrollador ni pago: compila la app desde el código fuente (licencia MIT, sin dependencias
privativas) y la firma con su clave.

1. Cree una cuenta gratuita en **gitlab.com**.
2. Publique una versión con etiqueta en GitHub (por ejemplo `v3.0.0`); el `versionCode` (300) y la descripción ya están en
   `fastlane/metadata/android/` en la raíz del repositorio (donde F‑Droid la busca).
3. En GitLab, haga *fork* de `fdroid/fdroiddata`, cree el archivo `metadata/io.github.oniiniuqrat.autoclicker.yml` a partir
   de [`fdroid/io.github.oniiniuqrat.autoclicker.yml`](fdroid/io.github.oniiniuqrat.autoclicker.yml) (requisitos y texto sugerido en [docs/FDROID.md](../docs/FDROID.md)) y abra una *merge request*
   titulada **"New app: AutoClicker Secure"**, indicando que usted es el autor.
4. Responda a las revisiones de los mantenedores. La aprobación puede tardar desde días hasta semanas.

> Nota: la app usa el servicio de accesibilidad para automatizar toques; indíquelo con claridad en la solicitud (ya está en la
> descripción). F‑Droid puede marcar "anti‑features" si lo considera necesario; esta app no tiene rastreadores, anuncios ni red.

## 6. Pruebas de campo recomendadas (Android)

| # | Prueba | Resultado esperado |
|---|---|---|
| A1 | Instalar y activar accesibilidad (incl. "ajustes restringidos" en Android 13) | El estado en la app dice ACTIVO y aparece el botón flotante |
| A2 | Capturar 2 puntos y *probar posición* | Cruz roja en cada punto; no se toca nada |
| A3 | Simular 5 ciclos de 1000 ms y luego Iniciar sobre una app de notas | 5 toques en los lugares correctos |
| A4 | Doble toque sobre una palabra y toque largo (800 ms) | Selección de palabra / menú contextual |
| A5 | Volumen: pulsación simple, doble pulsación y mantener 1 s con el motor activo | Baja el volumen / pausa / detiene |
| A6 | Botón flotante: arrastrar, desplegar menú, ocultar, opacidad | Todo responde |
| A7 | Ejecución de 10 min con la pantalla sin tocar | La pantalla no se apaga y MIUI no detiene el servicio |
| A8 | Girar el teléfono con un punto cerca del borde | El motor se detiene con un aviso, sin tocar fuera de la pantalla |
| A9 | Exportar un perfil e importarlo; importar un perfil de PC | Validación correcta; puntos fuera de pantalla desactivados |

## 7. Desarrollo

```
AppAndroid/
├── app/src/main/java/io/github/oniiniuqrat/autoclicker/
│   ├── core/Model.kt, Engine.kt, Store.kt   lógica pura (probada sin emulador)
│   ├── ClickService.kt                      servicio de accesibilidad (toques, volumen)
│   ├── FloatingPanel.kt                     panel flotante, captura y marcador
│   ├── MainActivity.kt, Repo.kt             interfaz principal
├── app/src/test/…                           pruebas unitarias
├── app/src/androidTest/…, app/src/debug/…   prueba de toques reales en emulador
└── fdroid/                                  plantilla de metadatos para fdroiddata
```

Compilar: `gradle -p AppAndroid testDebugUnitTest assembleRelease` (JDK 17, Gradle 8.13, Android SDK 36). Sin dependencias en
tiempo de ejecución: solo el framework de Android.
