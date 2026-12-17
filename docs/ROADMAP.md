# Hoja de ruta

## v3.0.x (mantenimiento)
- Confirmar en equipos físicos la lista de [pruebas manuales](TESTING.md) en Windows 10/11 y macOS; corregir lo que aparezca.
- Firma Authenticode de los scripts de Windows con un certificado de firma de código (Capa 1).
- Notarización de la `.app` de macOS (requiere cuenta de desarrollador de Apple).
- Icono `.icns`/`.ico` generado en CI.

## v3.1 (propuestas)
- Grabador de secuencias (posición + tipo de clic + retardo) a partir de clics reales del usuario.
- Arrastrar puntos directamente sobre el mapa del escritorio virtual.
- Variación aleatoria opcional y acotada del intervalo (±%) para evitar patrones rígidos.
- Traducción de la interfaz (inglés) con archivos de recursos.
- Backend Wayland mediante el portal `RemoteDesktop` de xdg-desktop-portal (con consentimiento explícito del usuario).

## Ideas evaluadas y descartadas
- Ejecución oculta o inicio automático con el sistema: contrario a la filosofía de control y transparencia del proyecto.
- Dependencias de terceros (pynput, PyObjC, AutoHotkey): aumentan la superficie de ataque y la necesidad de red para instalar.
