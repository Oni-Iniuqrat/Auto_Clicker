# AppMac — AutoClicker Secure Portable v3.0 para macOS

macOS 10.13 o posterior, Intel y Apple Silicon. Núcleo: [`Core-Py`](../Core-Py/) (CoreGraphics mediante ctypes, sin PyObjC).

## Requisitos

- Python 3.8+ con Tk: el instalador de [python.org](https://www.python.org/downloads/macos/) lo incluye
  (con Homebrew: `brew install python python-tk`).

## Ejecutar

- Portable: doble clic en **`AutoClicker.command`** (o `./AutoClicker.command menu` para la consola).
- Aplicación: **`AutoClicker Secure.app`** (generada con `./build.sh`).

## Permisos obligatorios

*Ajustes del Sistema → Privacidad y seguridad*:

1. **Accesibilidad**: active *AutoClicker Secure* (o *Terminal* si usa el `.command`). Si macOS lo solicita, añada también
   el intérprete de Python.
2. **Monitorización de entrada**: necesaria para los atajos globales F6/F7/F8.

Sin estos permisos macOS descarta los clics sin mostrar error; la aplicación lo indica en *Información*.

## Construir

```bash
./build.sh         # → dist/AutoClicker-Secure-3.0.0-macOS-app.zip y dist/autoclicker-secure-3.0.0-macos-portable.zip
../Security/integrity/sign-macos.sh "../dist/staging/macos-app/AutoClicker Secure.app" -    # firma ad-hoc opcional
```

La primera vez, macOS puede bloquear una app no notarizada: clic derecho → *Abrir*.
