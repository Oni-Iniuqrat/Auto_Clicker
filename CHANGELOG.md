# Registro de cambios

Formato basado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/); versiones según [SemVer](https://semver.org/lang/es/).

## [Sin publicar]

## [3.1.1] - 2026-12-20

### Corregido
- Android, *Capturar macro*: si el sistema tardaba en dejar pasar los toques, el gesto reproducido volvía a la capa y se
  grababa dos veces (podía repetirse). Ahora la capa no graba mientras reproduce, y reintenta el gesto (máx. 3) cuando ya
  lo deja pasar. Lo detectó la prueba en emulador con pantalla 1080×2400.

### Añadido
- F‑Droid: capturas de pantalla en `fastlane/metadata/android/en-US/images/phoneScreenshots`, generadas en el emulador por
  la prueba `ScreenshotTest`; metadatos completos (`Binaries`, `AllowedAPKSigningKeys`, `Changelog`, `WebSite`) y la guía
  `docs/FDROID.md` con el estado de cada requisito.
- CI de Android: trabajo *Compilación reproducible*, que compila el APK dos veces de forma independiente y exige que salgan
  idénticos. Resultado: idénticos byte a byte.
- README: sección *Contacto*.

## [3.1.0] - 2026-12-20

### Añadido
- Flujo de **publicación** (`.github/workflows/release.yml`): al subir la etiqueta `vX.Y.Z` construye y verifica los
  paquetes de Windows, Linux, macOS y Android (APK con firma definitiva obligatoria) y crea un **borrador** de versión con
  `SHA256SUMS`, las notas de este registro y la huella del certificado del APK. Guía: `docs/RELEASING.md`.
- **AppAndroid**: versión Android 8.0–16 en Kotlin sin dependencias ni permisos (`<uses-permission>`): servicio de
  accesibilidad, toques sencillo/doble/largo, tiempos en ms, botón flotante con menú, control por tecla de volumen, pantalla
  encendida, perfiles JSON compatibles, CI con emulador (toques reales), firma de prueba/definitiva y ficha F‑Droid.

- **Deslizar / arrastrar** en los cuatro sistemas. Un punto puede ser *Clic* o *Arrastre/Deslizar*: se pulsa en X,Y, se mueve en
  línea recta hasta EndX,EndY durante SwipeMs (50–5000 ms) y se suelta. En el esquema JSON se añaden los campos opcionales
  `Action`, `EndX`, `EndY` y `SwipeMs`; los perfiles anteriores siguen siendo válidos.
  - Android: hay dos formas de crearlo. "Capturar deslizamiento" registra el gesto real con su duración; en el editor se elige
    Deslizar con flechas ↑ ↓ ← → y una distancia en px, o con un fin X,Y libre.
  - Windows (SendInput), Linux (XTest / ydotool) y macOS (eventos *Dragged* de CoreGraphics): arrastre con el botón del perfil,
    configurable en la GUI (Acción, Fin X/Y, Duración) y en el menú CLI (editar punto).
  - Pruebas nuevas: lógica y JSON en los tres motores; arrastre real en Windows (pulsar en el inicio y soltar en el fin) y bajo
    Xvfb; deslizamiento real en el emulador Android, que comprueba que una lista se desplaza.

### Añadido (bandeja de Windows, macro en Android sin bloqueo y normas de comunidad)
- Windows: opción **Minimizar a la bandeja al iniciar o simular** (Configuración). La ventana se oculta y en el área de
  notificación queda un icono que muestra el estado y ofrece un menú: mostrar, pausar/reanudar, detener y emergencia. Doble
  clic restaura la ventana, que también vuelve sola al terminar la ejecución. Los atajos globales F6/F7/F8 siguen activos.
  Lo verifica la prueba de interfaz en CI.
- Android, **Capturar macro**: la interfaz de abajo ya responde durante la grabación. Hasta Android 13 no se pueden observar
  los toques de otras apps sin bloquearlos (la API para observarlos llegó en Android 14), así que cada gesto grabado se
  reproduce al instante sobre la app al soltar el dedo. La capa es casi transparente. Nueva prueba en emulador
  `macroCapturePassesTapsThrough`.
- Normas de comunidad de GitHub: `CODE_OF_CONDUCT.md`, plantillas de *issues* (error, mejora y barrera de accesibilidad;
  las vulnerabilidades se envían al aviso privado), plantilla de *pull request* con lista de seguridad, y `ACCESSIBILITY.md`
  con el estado real, las barreras conocidas y cómo reportarlas. Los iconos de Windows tienen nombre para lectores de
  pantalla.

### Añadido (Windows, Linux, macOS y Android: macros y eliminación múltiple)
- **Capturar macro** (Capturar ▾ en Windows y en la GUI Tk; opción 12 en el menú CLI; botón en Android). Graba en secuencia
  clics, arrastres y F9 (posición sin clic) con el tiempo entre ellos; ESC termina, o *✓ Terminar* en Android. Cada acción se
  guarda como un punto: un clic, o un arrastre con su duración real. La pausa hasta la acción siguiente queda como retardo
  propio del punto, de modo que la macro se reproduce con su ritmo original. Es compatible con el formato de perfil actual: no
  hay campos nuevos.
- **Eliminar ▾** (Windows y Tk): elimina el punto actual, los puntos seleccionados (la lista admite selección múltiple con Ctrl
  o Mayús) o todos, siempre con confirmación. En la CLI, *Eliminar* acepta uno, varios por número o todos. Android conserva
  sus controles actuales.
- La GUI Tk (Linux/macOS) iguala a Windows: Capturar ▾ (clic, arrastre, macro), Agregar manual ▾ (clic o arrastre),
  Eliminar ▾ y comandos del punto como iconos en el editor.
- Guía: se explica el desfase que se acumula en arrastres repetidos cuando el fin de uno no coincide con el inicio del
  siguiente. Es un efecto de la app que se arrastra, no del motor.
- Pruebas: conversión de macros y eliminación múltiple en los tres motores; grabador de macros con backend simulado (Python).

### Cambiado (App Windows, prueba de campo del arrastre)
- **Capturar ▾** y **Agregar manual ▾** abren un menú para elegir *Clic* o *Arrastre*. Un arrastre se captura arrastrando del
  inicio al fin, o con dos pulsaciones (clic/F9 en el inicio y en el fin); a mano se escribe como `X1,Y1,X2,Y2`. Antes solo se
  podía guardar un clic, y había que convertirlo después en el editor.
- Corregido: el panel "Punto seleccionado" recortaba el botón **Guardar cambios** cuando se añadieron los campos de arrastre.
  Ahora el panel se desplaza y sus comandos son iconos en la parte superior: guardar, duplicar, activar/desactivar, subir,
  bajar, probar posición y eliminar, cada uno con su ayuda emergente. Los nombres internos de los botones no cambian, así que
  los atajos, el bloqueo durante la ejecución y la CLI siguen igual.

### Cambiado (AppAndroid, tras la primera prueba de campo en Xiaomi)
- Menú flotante legible (240 dp de ancho, texto de 14–15 sp); antes quedaba recortado al ancho del botón.
- El botón flotante muestra el icono de la app cuando está inactivo y despliega el menú en la misma ventana, hacia arriba o
  hacia abajo según su posición en la pantalla.
- El estado se muestra en español (Espera inicial, Ejecutando, En pausa…), y al terminar aparece un aviso con el motivo.
- Pantalla principal con secciones desplegables coloreadas con la misma gama que el menú flotante.
- La guía de configuración incluye el botón "Abrir información de la app" (menú ⋮ → Permitir ajustes restringidos).

### Cambiado (AppAndroid, segunda prueba de campo)
- Botón flotante propio estilo AnyDesk: se pega al borde y abre un menú radial con iconos (iniciar/pausar, detener,
  emergencia, abrir app). *Simular* queda solo en la app.
- El botón aparece solo durante la ejecución, salvo que se active "Botón flotante siempre visible" (la ayuda lo recomienda
  al abrir la app por primera vez).
- Los toques automáticos que caen sobre el botón lo atraviesan en vez de activarlo, así que ya no interrumpen la ejecución.
- Barra superior con iconos ⓘ Ayuda, ⚙ Configuración y ♿ Accesibilidad; icono 🗑 para eliminar todos los puntos.

### Cambiado (AppAndroid, tercera prueba de campo)
- El botón flotante aparece solo al iniciar o simular y se oculta al terminar; se quita la opción "siempre visible".
- El botón vuelve a moverse libremente (ya no se pega al borde); el menú en semicírculo se abre hacia el centro.
- La ayuda explica cómo quitar el acceso directo de accesibilidad de Android, que la app no puede retirar.
- Corregido: un toque automático sobre el botón flotante abría su menú, porque desactivar el botón llegaba tarde. Ahora el
  botón ignora la entrada mientras el motor envía un toque que cae sobre él. Lo detectó y lo verifica la prueba en emulador
  `tapOnFloatingButtonDoesNotInterrupt`: 5 toques sobre el botón no abren el menú ni interrumpen la ejecución.

## [3.0.0] - 2026-12-17

### Añadido
- **App (Windows)**: interfaz gráfica WPF (tema oscuro/claro) con panel de estado, contadores, tiempo transcurrido y
  restante, barra de próxima acción y botones grandes; pestañas Ejecución, Puntos, Perfiles, Configuración y Registro.
- Motor nativo C# (`Engine.cs`) en hilo independiente: `Stopwatch`, `timeBeginPeriod(1)`, `SendInput`, verificación de
  posición, liberación de botones, modos *intervalo tras clic* y *cadencia fija*.
- DPI Per-Monitor-V2, enumeración de monitores, validación de puntos por monitor real.
- Administrador visual de puntos: captura con clic o F9, posición actual, manual, editar, renombrar, duplicar, ordenar,
  activar/desactivar, probar sin clic, retardo por punto; mapa del escritorio virtual.
- Perfiles JSON (crear, renombrar, duplicar, eliminar, exportar, importar con validación) y esquema compartido.
- Programación: inicio inmediato o con espera, límites por ciclos, clics y duración, pausa entre ciclos, tope de seguridad.
- Estadísticas de sesión en CSV y exportación; registro local sin datos privados.
- CLI: menú numérico y comandos no interactivos (`-Command run|simulate|add-point|...`).
- `Ejecutar.bat` (UAC opcional, rutas con espacios, códigos de salida) y `Ejecutar-CLI.bat`.
- **AppDeb (Linux)** y **AppMac (macOS)** sobre el núcleo `Core-Py` (Python estándar + ctypes): backends X11/XTest,
  CoreGraphics, ydotool (Wayland); GUI Tk y CLI equivalentes; paquetes `.tar.gz`, `.deb`, `.app` y `.zip`.
- **Security/**: manifiestos SHA-256 y firma (Capa 1), escáner de credenciales (Capa 2), auditoría de conexiones y
  proveedores de IA (Capa 3), pruebas de aislamiento (Capa 4), construcción de paquetes limpios (Capa 5).
- Pruebas automáticas (PowerShell sin Pester, `unittest`, X11 real bajo Xvfb) y CI en Windows, Ubuntu y macOS.

### Corregido (respecto a v2.3)
- La parada durante la espera inicial no tenía efecto.
- Posibles botones presionados al interrumpir.
- Coordenadas aceptadas en huecos entre monitores de distinto tamaño.

## [2.3] - 2026
Versión de consola: intervalos decimales, Stopwatch, F6/F7/F8, escritorio virtual. Ver [docs/HISTORY.md](docs/HISTORY.md).
