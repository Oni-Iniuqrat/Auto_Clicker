# App — AutoClicker Secure Portable v3.0 para Windows

Windows 10/11 · Windows PowerShell 5.1 (también PowerShell 7) · x64 y x86 · sin instalación · sin red.

## Ejecutar

| Archivo | Acción |
|---|---|
| `Ejecutar.bat` | Interfaz gráfica WPF (solicita UAC; `Ejecutar.bat sinadmin` para no elevar) |
| `Ejecutar-CLI.bat` | Menú de consola: opciones numéricas, ENTER confirma, 0 regresa/sale |
| `AutoClicker.ps1 -Command <cmd>` | Comandos no interactivos (`help` muestra la lista) |

```powershell
powershell -ExecutionPolicy Bypass -File .\AutoClicker.ps1 -Command run -ProfileName Pruebas -Cycles 5 -Interval 0,5 -Immediate
powershell -ExecutionPolicy Bypass -File .\AutoClicker.ps1 -Command simulate -ProfileName Trabajo -Duration 10
```

## Estructura

```
App/
├── Ejecutar.bat / Ejecutar-CLI.bat
├── AutoClicker.ps1          punto de entrada (-Mode GUI|CLI, -Command ...)
├── Modules/
│   ├── Engine.cs            motor nativo C# (SendInput, Stopwatch, DPI, monitores)
│   ├── Core.ps1             rutas, registro, configuración, integridad
│   ├── Validation.ps1       números, intervalos, perfiles, configuración
│   ├── Mouse.ps1            envoltorios de mouse/teclado
│   ├── Coordinates.ps1      escritorio virtual y administrador de puntos
│   ├── Profiles.ps1         perfiles JSON
│   ├── Statistics.ps1       estadísticas CSV
│   ├── Automation.ps1       puente perfil → motor
│   ├── Cli.ps1              menú y comandos de consola
│   └── Gui.ps1              interfaz WPF
├── UI/                      MainWindow.xaml, Coordinates.xaml, Profiles.xaml, Settings.xaml
├── Profiles/  Logs/         se llenan con el uso (config.json se crea al iniciar)
└── tests/Run-Tests.ps1      pruebas automáticas sin dependencias
```

## Pruebas

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Run-Tests.ps1
```

Más información: [manual](../docs/USER-GUIDE.md) · [arquitectura](../docs/ARCHITECTURE.md) · [pruebas](../docs/TESTING.md).
