# Pruebas y validación

## 1. Pruebas automáticas

| Suite | Comando | Qué cubre |
|---|---|---|
| Windows (sin dependencias) | `powershell -NoProfile -ExecutionPolicy Bypass -File App\tests\Run-Tests.ps1` | Sintaxis de todos los `.ps1`, BOM/codificación para PS 5.1, XAML bien formado, `x:Name` únicos, controles referenciados, funciones definidas y no duplicadas, JSON válidos, compilación del motor, números con coma/punto, intervalos, perfiles (CRUD, exportar/importar, rechazo de JSON malicioso), configuración (reparación y archivo corrupto), CSV, plan del motor. **En Windows además:** escritorio virtual y monitores, rechazo de puntos fuera de pantalla, simulación de 5 ciclos con tolerancia temporal, pausa que no cuenta en la duración, parada en la espera inicial y **clic real (SendInput) sobre un botón propio**. |
| Linux / macOS | `python3 -m unittest discover -s Core-Py/tests -v` | Validación, almacén (permisos 0700/0600, CRUD, importación con puntos fuera de pantalla, configuración corrupta, CSV, manifiesto), motor con backend simulado (precisión, multipunto con coordenadas negativas, puntos inactivos, doble clic, límite de clics, simulación, pausa, parada, atajos F6/F7/F8, cadencia fija, tope de seguridad, hueco entre monitores), CLI de extremo a extremo. |
| X11 real | `xvfb-run -a python3 -m unittest discover -s Core-Py/tests -k X11 -v` | Monitores y movimiento verificado con XTest; **3 clics reales recibidos por un botón Tk**. |
| Análisis estático | `Invoke-ScriptAnalyzer -Path App -Recurse` · `python3 -m pyflakes Core-Py` | Calidad del código. |
| Seguridad | `python3 Security/run_all.py [--build]` · `Security\run_all.ps1` | Capas 1–5 (ver [Security/README.md](../Security/README.md)). |

La CI ([.github/workflows/ci.yml](../.github/workflows/ci.yml)) ejecuta todo lo anterior en `windows-latest` (Windows
PowerShell 5.1 real), `ubuntu-latest` (con Xvfb) y `macos-latest`, y construye los paquetes de distribución.

### Resultados obtenidos (diciembre de 2026)

**Windows — CI `windows-latest`, Windows PowerShell 5.1.26100 (sesión interactiva, 1 monitor 1024×768):**

- `Run-Tests.ps1`: **30/30 correctas** (PowerShell 7: 29 correctas + 1 omitida a propósito).
- DPI del proceso: Per-Monitor-V2.
- Simulación de 5 ciclos a 100 ms: 405,3–405,6 ms de tiempo activo (ideal 400 ms).
- Clic real con `SendInput` sobre un botón WinForms propio: 3 enviados, 3 recibidos.
- Punto de entrada `AutoClicker.ps1` en proceso hijo (`list-profiles`, `add-point`, `simulate`, exigencia de `-Yes`).
- `Gui-Smoke.ps1`: ventana WPF real, 5 pestañas, puntos, mapa, simulación lanzada desde la interfaz (4/4 ciclos),
  estadísticas, tema claro; capturas en `docs/img/`.
- `Test-Isolation.ps1` conforme · `Watch-Connections.ps1`: ninguna conexión en 15 s · paquete `.zip` con manifiesto
  verificado (22 archivos) · PSScriptAnalyzer sin errores.

Durante este proceso la CI de Windows detectó y permitió corregir tres errores que no aparecían fuera de Windows: un objeto
extra emitido por la inicialización, `.Count` sobre `$null` en modo estricto de PS 5.1 y los recursos de tema de WPF
asignados como `PSObject`.

**Linux — CI Ubuntu 22.04 (Python 3.8 y 3.12) y entorno de desarrollo:**

- 28 pruebas del núcleo + 2 pruebas X11 reales bajo Xvfb (clics recibidos por un botón Tk: 3/3).
- `.deb` instalado con `apt`/`dpkg` y ejecutado; `.tar.gz` portable con detección de un archivo manipulado.
- GUI Tk revisada con capturas · pyflakes y shellcheck sin avisos · `Security/run_all.py --build` conforme.

**macOS:** el trabajo de CI está definido (pruebas del núcleo, backend CoreGraphics, `.app` con firma ad-hoc) y queda
pendiente de que GitHub asigne un ejecutor `macos-latest`. Hasta ver su resultado, considere macOS **no validado**.

**Pruebas de campo (equipos físicos del usuario, diciembre de 2026):**

- Windows: lista de pruebas manuales ejecutada, sin problemas.
- macOS: lista de pruebas manuales ejecutada, sin problemas.
- Debian: pendiente hasta reparar el sistema operativo del equipo de pruebas.

## 2. Lista de pruebas manuales recomendadas

Prepare una ventana inofensiva (Bloc de notas / editor de texto) como objetivo. Empiece siempre con **Simular** y pocos ciclos.

### Comunes (los tres sistemas)

| # | Prueba | Resultado esperado |
|---|---|---|
| 1 | Abrir la GUI y la CLI | Ambas abren; perfiles *Trabajo*, *Navegacion*, *Pruebas* creados la primera vez |
| 2 | Capturar un punto con clic y otro con F9 | Ambos aparecen en la lista y en el mapa; F9 no hace clic en la app de abajo |
| 3 | *Probar posición* | El cursor se mueve al punto sin clic |
| 4 | Simular 5 ciclos a 0,5 s | El cursor recorre los puntos; contadores correctos; sin clics |
| 5 | Ejecutar 5 ciclos a 0,5 s sobre el editor | 5 clics; termina con "Ciclos completados" |
| 6 | Intervalo `0,25` y `0.25` | Ambos se aceptan como 250 ms |
| 7 | F7 durante la ejecución, esperar 3 s, F7 | Pausa y reanuda; "Transcurrido" no avanza en pausa |
| 8 | F6 durante la ejecución | Se detiene; motivo "Detenido con tecla de acceso rápido" |
| 9 | F8 durante un doble clic rápido | Parada de emergencia; ningún botón queda presionado |
| 10 | Ejecución sin límites | Pide confirmación; se detiene con F6 |
| 11 | Duración máxima 10 s con una pausa de 5 s | Termina por duración tras ~15 s reales (10 s activos) |
| 12 | Varios puntos, uno desactivado, retardo propio en otro | Se omite el inactivo; se respeta el retardo |
| 13 | Doble clic sobre una palabra del editor | La palabra queda seleccionada |
| 14 | Botón derecho y central | Menú contextual / acción central |
| 15 | Crear, renombrar, duplicar, exportar, eliminar e importar un perfil | Operaciones correctas; el JSON importado se valida |
| 16 | Importar `shared/profiles/ejemplo-multimonitor.json` con un solo monitor | Puntos fuera de pantalla quedan desactivados |
| 17 | Cambiar tema, atajos (p. ej. F9/F10/F11) y reiniciar | Se conservan; F6 ya no detiene, la nueva tecla sí |
| 18 | Exportar estadísticas CSV | Archivo con una fila por sesión |
| 19 | Editar un byte de un archivo de un paquete oficial y abrir | Aviso de integridad con el archivo modificado |
| 20 | Cerrar la ventana durante una ejecución | Pide confirmación y detiene el motor |

### Windows

| # | Prueba | Resultado esperado |
|---|---|---|
| W1 | `Ejecutar.bat` desde una ruta con espacios y acentos (p. ej. `D:\Mis Programas\Auto Clicker`) | Inicia correctamente |
| W2 | Cancelar el UAC | Avisa y continúa sin administrador |
| W3 | Monitor secundario a la **izquierda** y otro **arriba** | Coordenadas negativas en el mapa; clics en el lugar correcto |
| W4 | Monitores con escala distinta (100 % y 150 %) | El clic cae exactamente en el punto capturado |
| W5 | Clic en una ventana ejecutada como administrador, sin y con UAC | Sin elevación no llega (Windows lo bloquea); con elevación sí |
| W6 | Windows PowerShell 5.1 x86 (`SysWOW64\WindowsPowerShell\v1.0\powershell.exe`) | Funciona igual |
| W7 | `Ejecutar-CLI.bat` → opción 9 | Muestra DPI Per-Monitor-V2, monitores e integridad |
| W8 | `Security\run_all.ps1` | Integridad, conexiones (ninguna) y aislamiento conformes |

### Linux

| # | Prueba | Resultado esperado |
|---|---|---|
| L1 | Sesión Xorg: GUI y clics | Funciona; F6/F7/F8 globales |
| L2 | Sesión Wayland con `ydotool` y backend `ydotool` | Clics funcionan; aviso de que no hay atajos globales ni verificación |
| L3 | `sudo apt install ./autoclicker-secure_3.0.0_all.deb`, menú de aplicaciones | Aparece el lanzador; datos en `~/.config/autoclicker-secure` (permisos 700/600) |
| L4 | `python3 Security/run_all.py --build` | Todo conforme y paquetes en `dist/` |

### macOS

| # | Prueba | Resultado esperado |
|---|---|---|
| M1 | Abrir sin permiso de Accesibilidad | Aviso claro en *Información* y en la barra inferior |
| M2 | Con Accesibilidad + Monitorización de entrada | Clics y F6/F7/F8 funcionan |
| M3 | Pantalla externa a la izquierda o arriba | Coordenadas negativas correctas |
| M4 | Pantalla Retina | Las coordenadas (en puntos) coinciden con la posición capturada |
| M5 | Doble clic en Finder sobre una carpeta | La carpeta se abre (clickState = 2) |
