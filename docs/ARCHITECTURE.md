# Arquitectura — AutoClicker Secure Portable v3.0

## 1. Objetivos y decisiones principales

| Requisito | Decisión | Motivo |
|---|---|---|
| Windows portable sin instalación, PS 5.1 | PowerShell 5.1 + **motor en C# compilado con `Add-Type`** + WPF | El temporizador y los clics viven en un hilo nativo: la GUI no se congela y la precisión no depende del intérprete. `Add-Type` usa el compilador incluido en .NET Framework 4.x (sin instalar nada). |
| Precisión temporal | `Stopwatch` (C#) / `time.perf_counter()` (Python) como **única referencia**; esperas cortas compensadas; `timeBeginPeriod(1)` en Windows | Evita la deriva que producía sumar `Start-Sleep` en v2.x. |
| GUI que no se bloquea | Motor en hilo propio; la GUI consulta un estado de solo lectura cada 100 ms (`DispatcherTimer` / `Tk.after`) | Sin llamadas cruzadas entre hilos de UI. |
| Linux y macOS sin dependencias pip | Python 3 (biblioteca estándar) + **ctypes** contra libX11/libXtst y CoreGraphics | Ningún paquete de terceros que auditar o descargar; funciona sin conexión. |
| Mismo comportamiento en los 3 sistemas | El motor Python replica la semántica del motor C# (mismos estados, límites, motivos de fin); esquema JSON común | Perfiles intercambiables y documentación única. |
| GUI + CLI sin limitaciones | Ambas interfaces llaman a las mismas funciones (`Automation.ps1` / `app.py`) | Paridad funcional garantizada por diseño. |
| Seguridad comprobable | Carpeta `Security/` independiente de las apps, ejecutable en local y en CI | Las comprobaciones no dependen del código que verifican. |

## 2. Componentes

### Windows (`App/`)

```
Ejecutar.bat ─► powershell.exe -STA -ExecutionPolicy Bypass(proceso) ─► AutoClicker.ps1
                                                                         │ dot-source en orden
  Core.ps1        rutas portables, Add-Type(Engine.cs), DPI, registro, config.json atómico, integridad SHA-256
  Validation.ps1  números con coma/punto, intervalos, nombres, validación de perfiles/config, teclas virtuales
  Mouse.ps1       envoltorios de ACv3.Mouse/Keyboard
  Coordinates.ps1 escritorio virtual, monitores, mapa escalado, CRUD de puntos, captura bloqueante (CLI)
  Profiles.ps1    perfiles JSON (crear/renombrar/duplicar/eliminar/exportar/importar), perfiles de ejemplo
  Statistics.ps1  sessions.csv y exportación CSV
  Automation.ps1  perfil → EnginePlan, inicio/parada/pausa, eventos del motor → registro, cierre de sesión
  Cli.ps1         menú numérico y comandos -Command
  Gui.ps1         carga de XAML, temas, eventos, captura asíncrona, mapa, refresco
  Engine.cs       ACv3: Native (user32/shcore/winmm), Dpi, VirtualDesktop, Mouse (SendInput), ClickEngine
UI/*.xaml         MainWindow (+ pestañas Coordinates, Profiles, Settings insertadas en tiempo de ejecución)
```

### Linux / macOS (`Core-Py/autoclicker/`)

```
cli.py        argparse + menú numérico; sin argumentos abre la GUI si hay entorno gráfico
gui_tk.py     interfaz Tk (ttk, tema oscuro/claro) equivalente a la WPF
app.py        contexto compartido: Store + backend + motor + operaciones de puntos
engine.py     ClickEngine (hilo), EnginePlan, cronómetro pausable
storage.py    rutas (portable/usuario), config, perfiles, registro, estadísticas, manifiesto SHA-256
validation.py interpretación y validación (equivalente a Validation.ps1)
backends/     base (contrato) · x11 (XTest+Xinerama) · macos (CoreGraphics) · ydotool (Wayland) · dummy (pruebas)
```

`AppDeb/` y `AppMac/` contienen solo **lanzadores** y **empaquetado**. Los lanzadores ejecutan Python en modo aislado
(`-I`): no se cargan módulos del directorio actual ni variables `PYTHON*`, lo que evita el secuestro de módulos.

## 3. Motor de ejecución

Estados: `Idle → Waiting (espera inicial) → Running ⇄ Paused → Finished | Error`.

```
por cada punto activo (en orden):
    validar que (x,y) está en un monitor real          ← no solo el rectángulo envolvente
    mover cursor y verificar posición (3 intentos)      ← si falla: clic omitido; 3 fallos seguidos detienen
    clic sencillo/doble (SendInput | XTest | CGEvent)    ← omitido en simulación
    si se completó el recorrido: ciclos += 1
    si se alcanzó un límite: fin (sin espera final)
    esperar intervalo (o retardo del punto) [+ pausa entre ciclos]
        bucle: sondear F6/F7/F8 · acumular solo tiempo no pausado · comprobar duración
finally: liberar botones, restaurar timer, registrar motivo
```

- **Intervalo tras clic**: la espera empieza al terminar el clic (requisito del prompt).
- **Cadencia fija**: `siguiente = siguiente + intervalo`; se espera `siguiente − ahora`; si el atraso supera un intervalo,
  se resincroniza (no hay ráfagas de recuperación).
- **Duración**: se mide con un cronómetro que se detiene en pausa y no incluye la espera inicial.
- **Atajos**: detección de flanco (solo pulsaciones nuevas), estado inicial leído al arrancar para evitar disparos falsos.
- **Emergencia**: detiene, marca el motivo y libera inmediatamente los botones.

## 4. Multimonitor y DPI

- Windows: el proceso se declara **Per-Monitor-V2** (respaldo: Per-Monitor, System-Aware) **antes** de cargar WPF, por lo
  que `GetCursorPos`/`SetCursorPos` trabajan en píxeles físicos coherentes en todos los monitores. Los monitores se
  enumeran con `EnumDisplayMonitors` + `GetMonitorInfo` + `GetDpiForMonitor`; los límites del escritorio virtual con
  `SM_XVIRTUALSCREEN…SM_CYVIRTUALSCREEN`. Nunca se asume que el principal empieza en 0,0.
- Un punto es válido solo si está **dentro de algún monitor** (el rectángulo envolvente puede contener huecos).
- macOS: coordenadas en **puntos** del espacio global de pantallas (negativas a la izquierda/arriba de la principal);
  la escala se informa por monitor.
- X11: coordenadas del *root window*; los monitores se obtienen con Xinerama (si no está, se usa la pantalla completa).

## 5. Datos

- `config.json` y perfiles se escriben de forma **atómica** (archivo temporal + reemplazo); en POSIX con permisos 0600.
- Si `config.json` está dañado se renombra a `config.json.corrupto-<fecha>` y se usan valores predeterminados; los
  valores inválidos individuales se reparan.
- Esquema de perfil: [`shared/profile.schema.json`](../shared/profile.schema.json). Nombres de archivo derivados del nombre
  del perfil sin acentos ni caracteres de ruta (`Navegación Web` → `navegacion-web.json`).
- Importación: tamaño máximo 2 MB, validación completa, nombres únicos, puntos fuera de pantalla desactivados.

## 6. Seguridad en el diseño (resumen)

- Sin APIs de red en el código de las aplicaciones (verificado por `Security/network/audit_connections.py`).
- Sin persistencia: no hay servicios, tareas programadas, claves Run ni LaunchAgents.
- XAML cargados sin `x:Class` ni manejadores en línea; subprocesos (solo `ydotool`, `xdg-open`/`open`) con lista de
  argumentos fija, sin shell.
- Registro sin datos de otras aplicaciones.
- La política de ejecución de PowerShell solo se omite para el proceso lanzado por `Ejecutar.bat`.

Ver [Security/README.md](../Security/README.md).

## 7. Limitaciones conocidas

- Wayland nativo: la seguridad de Wayland impide leer la posición global del cursor y las teclas globales; con `ydotool`
  se hace clic, pero sin verificación de posición ni F6/F7/F8 (use los botones o Q/P en consola).
- macOS: los eventos sintéticos requieren Accesibilidad; con `.app` sin firmar macOS puede atribuir el permiso al
  intérprete de Python.
- Windows: no es posible hacer clic en el escritorio seguro (UAC, pantalla de bloqueo) — es intencionado.
- WPF en un proceso Per-Monitor-V2 dibuja la ventana con la escala del monitor inicial; si mueve la ventana a otro
  monitor con distinta escala puede verse algo más grande o pequeña (las coordenadas no se ven afectadas).
