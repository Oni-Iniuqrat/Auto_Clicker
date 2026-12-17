# Core-Py — núcleo multiplataforma (Linux y macOS)

Python 3.8+ y **solo la biblioteca estándar**. El control del mouse usa `ctypes` contra bibliotecas del sistema.

```
autoclicker/
├── __main__.py      python3 -m autoclicker
├── cli.py           argparse + menú numérico
├── gui_tk.py        interfaz Tk
├── app.py           contexto compartido (almacén + backend + motor)
├── engine.py        motor en hilo propio (misma semántica que App/Modules/Engine.cs)
├── storage.py       configuración, perfiles, registro, estadísticas, manifiesto
├── validation.py    números con coma/punto, intervalos, validación
└── backends/        x11 (libX11 + libXtst + libXinerama) · macos (CoreGraphics) · ydotool · dummy
```

Ejecutar desde el repositorio: `../AppDeb/autoclicker.sh` (Linux) o `../AppMac/AutoClicker.command` (macOS),
o directamente `python3 -m autoclicker --help` desde esta carpeta.

Variables de entorno: `AUTOCLICKER_HOME` (carpeta de datos), `AUTOCLICKER_SCREEN` (tamaño `ANCHOxALTO` para Wayland).

Pruebas: `python3 -m unittest discover -s tests -v` (y `xvfb-run -a …` para las pruebas X11 reales).
