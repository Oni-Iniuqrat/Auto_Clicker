<p align="center">
  <img src="shared/icon.svg" width="112" alt="AutoClicker Secure Portable">
</p>

<h1 align="center">AutoClicker Secure Portable v3.0</h1>

<p align="center">
  Automatización de clics del mouse <b>portable</b>, <b>multiplataforma</b>, <b>sin red</b> y <b>siempre bajo control del usuario</b>.<br>
  Windows · Linux · macOS — GUI y CLI completas — perfiles JSON compartidos — capa de seguridad verificable.
</p>

<p align="center">
  <a href="LICENSE"><img alt="Licencia MIT" src="https://img.shields.io/badge/licencia-MIT-blue"></a>
  <img alt="Versión" src="https://img.shields.io/badge/versión-3.0.0-informational">
  <img alt="Windows" src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6">
  <img alt="Linux" src="https://img.shields.io/badge/Linux-X11%20%7C%20Wayland*-FCC624">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-10.13%2B-black">
  <a href="../../actions"><img alt="CI" src="https://github.com/Oni-Iniuqrat/Auto_Clicker/actions/workflows/ci.yml/badge.svg"></a>
</p>

---

## Índice

- [Qué es](#qué-es)
- [Versiones por sistema operativo](#versiones-por-sistema-operativo)
- [Inicio rápido](#inicio-rápido)
- [Funciones](#funciones)
- [Arquitectura y capas de seguridad](#arquitectura-y-capas-de-seguridad)
- [Estructura del repositorio](#estructura-del-repositorio)
- [Capturas](#capturas)
- [Estado de validación](#estado-de-validación)
- [Documentación](#documentación)
- [Historia del proyecto](#historia-del-proyecto)
- [Licencia](#licencia)

## Qué es

AutoClicker Secure Portable automatiza clics en una o varias posiciones de la pantalla con intervalos precisos.
Es la evolución de las versiones de consola v0–v2.3 (PowerShell). La v3.0 incorpora interfaz gráfica, administrador visual de
puntos con mapa del escritorio virtual multimonitor, perfiles, programación de ejecución, estadísticas y una capa de
seguridad aparte para probar y validar las aplicaciones.

Principios: **estabilidad, precisión temporal, compatibilidad multipantalla, facilidad de uso, portabilidad, seguridad y
mantenimiento**. La aplicación no se instala como servicio, no se inicia sola con el sistema, no oculta su ejecución y
**no realiza conexiones de red**.

## Versiones por sistema operativo

| Carpeta | Sistema | Tecnología | GUI | CLI | Paquetes |
|---|---|---|---|---|---|
| [`App/`](App/) | Windows 10/11 (x64/x86) | PowerShell 5.1 + motor C# (Add-Type) + WPF | WPF | Menú numérico + comandos | `.zip` portable |
| [`AppDeb/`](AppDeb/) | Linux (Debian/Ubuntu y derivadas) | Python 3.8+ (stdlib) + ctypes XTest | Tk | Menú numérico + comandos | `.tar.gz` portable, `.deb` |
| [`AppMac/`](AppMac/) | macOS 10.13+ (Intel y Apple Silicon) | Python 3.8+ (stdlib) + ctypes CoreGraphics | Tk | Menú numérico + comandos | `.app`, `.zip` portable |
| [`AppAndroid/`](AppAndroid/) | Android 8.0–16 (MIUI/HyperOS incluidos) | Kotlin, servicio de accesibilidad, sin dependencias ni permisos | Pantalla principal + botón flotante | — (control por botón flotante y tecla de volumen) | `.apk` firmado; ficha para F‑Droid |

`AppDeb` y `AppMac` comparten el núcleo [`Core-Py/`](Core-Py/). Las tres versiones usan el **mismo formato de perfil**
([`shared/profile.schema.json`](shared/profile.schema.json)), por lo que un perfil se puede exportar en un sistema e importar en otro
(las coordenadas se validan y los puntos fuera de pantalla se importan desactivados).

\* En Wayland nativo se usa el backend opcional `ydotool` (sin lectura de posición ni atajos globales, por diseño de Wayland).

## Inicio rápido

### Windows
1. Descargue y descomprima `AutoClicker-Secure-Portable-3.0.0-Windows.zip` (o copie la carpeta `App`) en cualquier carpeta o memoria USB.
2. Doble clic en **`Ejecutar.bat`** → acepte UAC (o `Ejecutar.bat sinadmin`).  Modo consola: **`Ejecutar-CLI.bat`**.
3. Pestaña **Puntos** → *Capturar (clic o F9)* → pestaña **Ejecución** → **Simular** primero, luego **Iniciar**.

### Linux
```bash
sudo apt install python3 python3-tk libxtst6        # dependencias (normalmente ya presentes)
tar xzf autoclicker-secure-3.0.0-linux-portable.tar.gz && cd autoclicker-secure-3.0.0-linux
./autoclicker.sh            # GUI      |  ./autoclicker.sh menu   (consola)
# o instalado:  sudo apt install ./autoclicker-secure_3.0.0_all.deb && autoclicker-secure
```

### macOS
1. Instale Python 3 desde python.org (incluye Tk).
2. Abra `AutoClicker Secure.app` (o `AutoClicker.command` en la versión portable).
3. Conceda **Accesibilidad** (y **Monitorización de entrada** para F6/F7/F8) en *Ajustes del Sistema → Privacidad y seguridad*.

### Desde el repositorio
```bash
git clone https://github.com/Oni-Iniuqrat/Auto_Clicker.git && cd Auto_Clicker
# Windows:  App\Ejecutar.bat        Linux: AppDeb/autoclicker.sh        macOS: AppMac/AutoClicker.command
```

## Funciones

- **Motor preciso en hilo propio**: reloj monotónico (Stopwatch / `perf_counter`), sin acumular `sleep`, compensación del tiempo
  de cada operación, pausa/reanudación que no cuenta en la duración, modo *intervalo tras clic* o *cadencia fija sin deriva*.
- **Clic** izquierdo, derecho o central; sencillo o doble (separación configurable).
- **Intervalos**: 0.1 · 0.25 · 0.5 · 1 · 2 · 3 · 5 · 10 · 30 s, o personalizado en segundos/milisegundos — acepta `0,25` y `0.25`.
- **Límites**: ciclos, clics, duración máxima, tope de seguridad configurable, confirmación obligatoria para ejecución sin límites.
- **Programación**: inicio inmediato o con espera, detención automática al cumplir el límite. Sin ejecución oculta ni arranque automático.
- **Seguridad durante la ejecución**: F6 detener · F7 pausar/reanudar · F8 emergencia (globales y configurables); liberación de botones
  al detener; validación de coordenadas contra los monitores reales antes de cada clic; verificación de posición del cursor.
- **Administrador visual de puntos**: capturar con clic o **F9** (F9 no hace clic sobre la app de abajo), posición actual, manual,
  editar, renombrar, duplicar, ordenar, activar/desactivar, probar sin clic, retardo propio por punto.
- **Mapa del escritorio virtual**: monitores (incluidos los situados a la izquierda o arriba, con coordenadas negativas), escala DPI y puntos.
- **Perfiles JSON**: crear, renombrar, duplicar, eliminar, exportar e importar con validación.
- **Estadísticas** (ciclos, clics, tiempos, motivo de fin) exportables a CSV; **registro** local sin datos privados.
- **Temas oscuro y claro**, guardado automático y restauración de valores predeterminados.
- **CLI completa**: menú numérico (ENTER confirma, 0 regresa/sale) y comandos no interactivos para scripts.

## Arquitectura y capas de seguridad

```
                 ┌──────────────────────── Capa 0 · Versatilidad ────────────────────────┐
                 │   App (Windows)            AppDeb (Linux)           AppMac (macOS)    │
                 │   WPF + CLI                Tk + CLI                 Tk + CLI          │
                 │   PowerShell 5.1           └────── Core-Py (Python stdlib) ──────┘    │
                 │   Motor C# (Add-Type)      backends: X11/XTest · ydotool · CoreGraphics│
                 │                 shared/profile.schema.json (formato común)            │
                 └───────────────────────────────────────────────────────────────────────┘
  Security/ (independiente de las apps, para pruebas y validación)
   Capa 1 Integridad    SHA-256 (integrity.sha256 verificado al iniciar), firma Authenticode / codesign / GPG
   Capa 2 Privacidad    escáner de credenciales y archivos secretos; .gitignore; registros sin datos privados
   Capa 3 Conexiones    auditoría estática de APIs de red y proveedores de IA; vigilancia de sockets en ejecución
   Capa 4 Aislamiento   datos en una sola carpeta (0700/0600), sin persistencia, proyectos independientes
   Capa 5 Distribución  paquetes por lista blanca, sin credenciales ni archivos internos, SHA256SUMS
```

Detalles: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) · [Security/README.md](Security/README.md) · [SECURITY.md](SECURITY.md)

## Estructura del repositorio

```
Auto_Clicker/
├── App/                    Windows: Ejecutar.bat, Ejecutar-CLI.bat, AutoClicker.ps1
│   ├── Modules/            Core, Validation, Mouse, Coordinates, Profiles, Statistics,
│   │                       Automation, Cli, Gui (.ps1) + Engine.cs (motor nativo)
│   ├── UI/                 MainWindow, Coordinates, Profiles, Settings (.xaml)
│   ├── Profiles/ Logs/     datos del usuario (se crean al usar; no se versionan)
│   └── tests/              Run-Tests.ps1 (sin dependencias)
├── Core-Py/                Núcleo Linux/macOS: autoclicker/ (cli, gui_tk, engine, storage,
│                           validation, backends/{x11, macos, ydotool, dummy}) + tests/
├── AppDeb/                 Linux: autoclicker.sh, build.sh, packaging/ (.desktop, control)
├── AppMac/                 macOS: AutoClicker.command, build.sh, packaging/ (Info.plist, launcher)
├── AppAndroid/             Android: app Kotlin (Gradle), pruebas, plantilla F-Droid, manual en README
├── fastlane/               ficha de la app Android para F-Droid (descripciones, icono, cambios por versión)
├── Security/               Capa de seguridad: integrity/ privacy/ network/ isolation/ distribution/
├── shared/                 profile.schema.json, perfiles de ejemplo, icono
├── docs/                   Arquitectura, guía de uso, pruebas, historia, prompt maestro
└── .github/workflows/      CI en Windows, Ubuntu (Xvfb) y macOS + seguridad
```

## Capturas

| Windows (WPF) — editor de puntos y mapa | Windows — simulación en curso |
|---|---|
| ![Windows puntos](docs/img/windows-puntos.jpg) | ![Windows ejecución](docs/img/windows-ejecucion.jpg) |
| **Windows — tema claro** | **Linux (Tk) — editor de puntos** |
| ![Windows tema claro](docs/img/windows-tema-claro.jpg) | ![Linux Tk](docs/img/linux-tk-puntos.jpg) |

Las capturas de Windows las genera la CI en `windows-latest` con la ventana WPF real (`App/tests/Gui-Smoke.ps1`).

## Estado de validación

Resultados **ejecutados de verdad** (diciembre de 2026):

| Sistema | Qué se ejecutó | Resultado |
|---|---|---|
| **Windows** (CI `windows-latest`, Windows PowerShell 5.1.26100) | 30 pruebas: estáticas, lógica, motor C# compilado por PS 5.1, DPI Per-Monitor-V2, simulación de 5 ciclos a 100 ms (**405 ms medidos, ideal 400**), pausa, parada, punto de entrada `AutoClicker.ps1` y **clic real con SendInput: 3 enviados / 3 recibidos por un botón** | ✅ |
| Windows | GUI WPF real: pestañas, puntos, mapa, simulación lanzada desde la interfaz, tema claro (capturas arriba) | ✅ |
| Windows | Aislamiento (solo escribe en su carpeta, sin inicio automático), conexiones en ejecución (**ninguna**), paquete `.zip` con manifiesto verificado | ✅ |
| Windows | Las mismas pruebas en PowerShell 7 · PSScriptAnalyzer sin errores | ✅ |
| **Linux** (CI Ubuntu 22.04, Python 3.8 y 3.12; y entorno de desarrollo) | 28 pruebas del núcleo + **clics reales XTest bajo Xvfb (3/3 recibidos por un botón Tk)**, GUI Tk revisada con capturas | ✅ |
| Linux | `.deb` instalado y ejecutado; `.tar.gz` portable con detección de manipulación (integridad) | ✅ |
| Seguridad | Capas 1–5 sobre el repositorio y los paquetes (`Security/run_all.py --build`) | ✅ conforme |
| **Windows** (equipo físico del usuario, dic-2026) | Lista de pruebas manuales de `docs/TESTING.md` | ✅ sin problemas |
| **macOS** (equipo físico del usuario, dic-2026) | Lista de pruebas manuales de `docs/TESTING.md` | ✅ sin problemas |
| **Debian** (equipo físico) | Lista de pruebas manuales | ⏳ pendiente (reparación del sistema operativo) |
| **Android** (CI: emulador Android 13) | Pruebas unitarias del motor; lint; **0 permisos declarados**; APK firmado v2/v3; servicio de accesibilidad real: **3 toques enviados / 3 recibidos** por un botón | ✅ |
| **Android** (equipo físico, MIUI 14) | Lista A1–A9 de [AppAndroid/README.md](AppAndroid/README.md#6-pruebas-de-campo-recomendadas-android) | ⏳ pendiente (pruebas de campo del usuario) |

**Aún sin confirmar en equipo físico:** Debian/Linux (pendiente de reparar el sistema operativo).
Use la [lista de pruebas manuales](docs/TESTING.md) y no las dé por superadas hasta ejecutarlas en su equipo.

## Documentación

| Documento | Contenido |
|---|---|
| [docs/USER-GUIDE.md](docs/USER-GUIDE.md) | Manual breve de uso (incluido en los paquetes como `LEEME.md`) |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Diseño, motor, multimonitor/DPI, formato de datos, decisiones |
| [docs/TESTING.md](docs/TESTING.md) | Pruebas automáticas y lista de pruebas manuales por sistema operativo |
| [Security/README.md](Security/README.md) | Capas 1–5 y cómo ejecutar cada control |
| [docs/HISTORY.md](docs/HISTORY.md) | Evolución v0 → v3.0 |
| [docs/PROMPT-v3.0.md](docs/PROMPT-v3.0.md) | Prompt maestro de la v3.0 |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Próximos pasos |
| [CHANGELOG.md](CHANGELOG.md) | Cambios por versión |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Cómo contribuir |

## Historia del proyecto

v0 (script básico) → v1/v2.0 (menú, configuración JSON, multipunto) → v2.1–v2.2 (captura visual, escritorio virtual)
→ v2.3 (intervalos decimales y Stopwatch) → **v3.0 (GUI, perfiles, editor visual, multiplataforma y capa de seguridad)**.
Ver [docs/HISTORY.md](docs/HISTORY.md).

## Uso responsable

Use la herramienta solo en equipos y aplicaciones donde tenga permiso. Algunos juegos y servicios prohíben la automatización
en sus condiciones de uso. La aplicación nunca hace clic en avisos de UAC ni en el escritorio seguro de Windows.

## Licencia

[MIT](LICENSE) © 2026 Oni-Iniuqrat.

## Comunidad

[Código de conducta](CODE_OF_CONDUCT.md) · [Cómo contribuir](CONTRIBUTING.md) · [Seguridad](SECURITY.md) ·
[Accesibilidad](ACCESSIBILITY.md)

## Contacto

- Errores y propuestas: [issues de GitHub](https://github.com/Oni-Iniuqrat/Auto_Clicker/issues) (con plantillas).
- Vulnerabilidades: aviso privado de seguridad, ver [SECURITY.md](SECURITY.md).
- Autor y mantenedor: [Oni-Iniuqrat](https://github.com/Oni-Iniuqrat) en GitHub.
