# AppDeb — AutoClicker Secure Portable v3.0 para Linux

Debian, Ubuntu, Linux Mint, Pop!_OS y derivadas (también otras distribuciones con Python 3.8+). Núcleo: [`Core-Py`](../Core-Py/).

## Requisitos

```bash
sudo apt install python3 python3-tk libx11-6 libxtst6     # normalmente ya instalados en un escritorio
sudo apt install ydotool                                   # opcional: sesiones Wayland nativas
```

## Ejecutar

```bash
./autoclicker.sh                 # GUI (Tk); sin entorno gráfico o sin Tk abre el menú
./autoclicker.sh menu            # menú de consola (opciones numéricas, 0 = regresar)
./autoclicker.sh run -p Pruebas --cycles 5 --interval 0,5 --immediate
./autoclicker.sh --help
```

## Construir paquetes

```bash
./build.sh        # → dist/autoclicker-secure-3.0.0-linux-portable.tar.gz y dist/autoclicker-secure_3.0.0_all.deb
```

El `.deb` instala en `/opt/autoclicker-secure`, crea `/usr/bin/autoclicker-secure` y un acceso en el menú. No instala
servicios ni arranque automático. Datos del usuario en `~/.config/autoclicker-secure` (permisos 700/600).

## Sesiones gráficas

| Sesión | Backend | Notas |
|---|---|---|
| Xorg (X11) | `x11` (XTest) | Completo: clics, verificación de posición, F6/F7/F8 globales, multimonitor (Xinerama) |
| Wayland + XWayland | `x11` | Solo afecta a ventanas XWayland; recomendado iniciar sesión en "Xorg" |
| Wayland nativo | `ydotool` | Requiere `ydotoold`; sin lectura de posición ni atajos globales (restricción de Wayland). Defina `AUTOCLICKER_SCREEN=1920x1080` para validar coordenadas |
