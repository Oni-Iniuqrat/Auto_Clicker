# Accesibilidad

AutoClicker Secure Portable busca que cualquier persona pueda configurar y **detener** la automatización con la ayuda
técnica que use. Esta página describe el estado actual con honestidad, las barreras conocidas y cómo reportar nuevas.

## Qué ofrece hoy

| Área | Windows (WPF) | Linux / macOS (Tk) | Android |
|---|---|---|---|
| Detener sin ratón | F6 detener, F7 pausar, F8 emergencia (globales) | Mismos atajos globales y ESC en capturas | Tecla volumen‑abajo (doble = pausa, mantener 1 s = detener) y botón flotante |
| Menú sin interfaz gráfica | CLI con menú numérico (`Ejecutar-CLI.bat`) | CLI con menú numérico | — |
| Temas | Claro y oscuro | Claro y oscuro | Sigue el tema del sistema (Android 10+) |
| Nombres para lectores de pantalla | Botones de icono con `AutomationProperties.Name` y ayuda emergente | Botones de texto; los iconos del editor muestran su nombre abajo | `contentDescription` en el botón flotante, sus acciones y las flechas |
| Tiempos | Todos editables en ms; confirmación de ejecución sin límites | Igual | Todos en ms |

## Barreras conocidas

- **Mapa del escritorio virtual** (Windows y Tk): es solo visual. La misma información (puntos, coordenadas y monitor) está
  en la lista de puntos y en el editor.
- **Captura por clic**: requiere ratón. Alternativas: *Agregar manual* (coordenadas escritas), *Usar posición actual
  (en 3 s)* y, en la CLI, la entrada numérica.
- **Android, captura de puntos y macros**: se basa en gestos sobre la pantalla. Con TalkBack activo, los gestos se
  interpretan como gestos de TalkBack. Alternativa: *Agregar manual* y el editor del punto (flechas y fin X,Y).
- La app automatiza gestos mediante el servicio de accesibilidad de Android. Esto **no** es una ayuda técnica para la
  persona usuaria, y se documenta así en la ficha.

## Entornos de prueba

Las pruebas automáticas verifican el funcionamiento (CI en Windows, Linux, macOS y emulador Android), pero no con lectores
de pantalla. La compatibilidad con NVDA, Narrador, Orca, VoiceOver o TalkBack todavía no está verificada: los reportes
son bienvenidos.

## Reportar una barrera

Abra un *issue* con la plantilla **Barrera de accesibilidad**. Indique la versión, la ayuda técnica y qué no pudo hacer.
Las barreras que impiden **detener** la automatización se tratan con prioridad alta.
