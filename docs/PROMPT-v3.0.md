# Prompt maestro — AutoClicker Portable v3.0

> Documento original del proyecto (`PROMT v3.0.txt`), conservado como referencia de requisitos.
> La implementación resultante y sus ampliaciones (multiplataforma y capa de seguridad) se describen en
> [ARCHITECTURE.md](ARCHITECTURE.md) y en el [README](../README.md). La tabla final muestra cómo se cubrió cada sección.

---

## 1. ROL Y OBJETIVO

Actúa como un desarrollador senior especializado en PowerShell 5.1, Windows API, automatización de escritorio, interfaces gráficas WPF y optimización de aplicaciones portables.

Desarrolla una aplicación denominada:

- AutoClicker Portable v3.0

La aplicación debe ser una evolución completa de las versiones v2.0, v2.2 y v2.3, conservando las funcionalidades que ya funcionan y corrigiendo sus limitaciones.

El resultado debe ser una aplicación estable, modular, documentada, portable y sencilla de utilizar.

## 2. COMPATIBILIDAD

- Windows 10 y Windows 11.
- Windows PowerShell 5.1.
- Arquitecturas x64 y x86 cuando sea viable.
- No requerir instalación.
- No depender de servicios externos.
- No requerir conexión a Internet.
- Configuración almacenada localmente.
- Ejecución mediante un archivo BAT.
- Solicitar permisos de administrador antes de iniciar cuando sean necesarios.

## 3. INTERFAZ GRÁFICA

- Implementar una interfaz gráfica WPF con diseño moderno.

Características:

- Tema oscuro y claro.
- Panel principal con estado de ejecución.
- Indicador de intervalo seleccionado.
- Contador de clics y ciclos.
- Indicador de tiempo transcurrido.
- Indicador de tiempo restante.
- Botones grandes y claramente identificados.
- Diseño adaptable a diferentes resoluciones.
- Navegación sencilla.
- Confirmaciones para acciones importantes.

La interfaz debe evitar bloqueos durante la ejecución.

Utilizar una arquitectura asíncrona o un mecanismo de ejecución independiente que permita actualizar la interfaz sin congelarla.

## 4. MOTOR DE AUTOMATIZACIÓN

- Implementar un motor de ejecución confiable.

Configuraciones:

- Clic izquierdo.
- Clic derecho.
- Clic central.
- Clic sencillo.
- Doble clic.
- Intervalos configurables.
- Cantidad de ciclos.
- Cantidad de clics.
- Duración máxima.
- Ejecución continua con confirmación.
- Espera inicial.
- Pausa entre posiciones.
- Intervalos

Permitir:

- 0.1 segundos.
- 0.25 segundos.
- 0.5 segundos.
- 1 segundo.
- 2 segundos.
- 3 segundos.
- 5 segundos.
- 10 segundos.
- 30 segundos.
- Personalizado en segundos.
- Personalizado en milisegundos.

El sistema debe interpretar correctamente los valores decimales, admitiendo punto y coma como separadores decimales.

- Precisión temporal
- Utilizar Stopwatch para medir tiempos transcurridos.
- No utilizar esperas fijas acumulativas como referencia principal del reloj.
- Compensar el tiempo consumido por las operaciones.
- No acumular retrasos innecesarios.
- Mantener la capacidad de pausar y reanudar.
- Mostrar el tiempo restante de cada intervalo.

El intervalo debe comenzar después de finalizar la operación de clic.

## 5. CONTROLES DE SEGURIDAD

Atajos globales:

- F6: detener ejecución.
- F7: pausar y reanudar.
- F8: parada de emergencia.

La parada debe liberar cualquier botón del mouse que pudiera permanecer presionado.

Incluir:

- Confirmación para ejecución infinita.
- Indicador visible cuando el motor está activo.
- Límite máximo configurable de ciclos.
- Registro de errores.
- Botón de detener siempre accesible.
- No ejecutar clics fuera de las coordenadas configuradas.

## 6. ADMINISTRADOR VISUAL DE COORDENADAS

- Esta será una de las características principales de la v3.0.

- Implementar un administrador visual de puntos.

Funciones:

- Capturar posición mediante clic.
- Consultar posición actual del cursor.
- Introducir coordenadas manualmente.
- Guardar posiciones.
- Editar posiciones.
- Eliminar posiciones.
- Duplicar posiciones.
- Cambiar nombres.
- Ordenar puntos.
- Activar o desactivar puntos individualmente.
- Probar una posición sin generar clic.

Cada punto debe almacenar:

- Nombre.
- Coordenada X.
- Coordenada Y.
- Estado activo/inactivo.
- Orden de ejecución.
- Identificador único.

## 7. COMPATIBILIDAD MULTIMONITOR

- Soportar escritorios extendidos.

Debe contemplar:

- Monitor principal.
- Monitor secundario a la derecha.
- Monitor secundario a la izquierda.
- Monitor secundario arriba.
- Monitores con coordenadas negativas.
- Diferentes resoluciones.
- Diferentes escalas DPI cuando sea técnicamente viable.
- Utilizar las métricas del escritorio virtual de Windows.

La captura visual no debe asumir que el monitor principal comienza en X=0, Y=0.

- Mostrar los límites del escritorio virtual.

- Validar las coordenadas antes de ejecutar una operación.

## 8. NUEVA FUNCIÓN: EDITOR VISUAL DE PUNTOS

Crear una vista de administración que permita:

- Visualizar los puntos registrados.
- Mostrar su nombre.
- Mostrar sus coordenadas.
- Identificar cuáles están activos.
- Modificar su orden.
- Seleccionar un punto para editarlo.

Si es técnicamente viable, desarrollar una representación visual del escritorio virtual con los monitores y la ubicación aproximada de los puntos.

La representación debe ser informativa y no depender de capturas de pantalla innecesarias.

## 9. NUEVA FUNCIÓN: PERFILES

- Permitir crear múltiples perfiles.

Ejemplos:

- Trabajo.
- Navegación.
- Pruebas.
- Perfil personalizado.

Cada perfil debe guardar:

- Intervalo.
- Espera inicial.
- Tipo de clic.
- Doble clic.
- Puntos.
- Orden de ejecución.
- Cantidad de ciclos.
- Duración.
- Estado de los puntos.

Permitir:

- Crear.
- Renombrar.
- Duplicar.
- Eliminar.
- Exportar.
- Importar.
- Los perfiles deben almacenarse en archivos JSON.

- Validar los datos importados antes de cargarlos.

## 10. NUEVA FUNCIÓN: PROGRAMACIÓN DE EJECUCIÓN

Agregar opciones para:

- Iniciar inmediatamente.
- Iniciar después de una espera.
- Ejecutar durante una duración determinada.
- Ejecutar una cantidad determinada de ciclos.
- Detener automáticamente al finalizar.
- No implementar ejecución oculta ni mecanismos de persistencia automática al iniciar Windows.

## 11. ESTADÍSTICAS Y REGISTROS

Mostrar:

- Total de ciclos.
- Total de clics.
- Tiempo transcurrido.
- Tiempo restante.
- Intervalo configurado.
- Punto actual.
- Estado del motor.
- Crear un registro local de eventos y errores.

- Permitir exportar estadísticas en CSV.

- No registrar información privada de las aplicaciones utilizadas.

## 12. CONFIGURACIÓN GENERAL

Incluir:

- Tema visual.
- Atajos de teclado.
- Intervalo predeterminado.
- Espera inicial predeterminada.
- Botón predeterminado.
- Doble clic predeterminado.
- Carpeta de perfiles.
- Carpeta de registros.
- Restaurar valores predeterminados.
- Guardar automáticamente los cambios.

## 13. ARQUITECTURA DEL PROYECTO

- Separar el código en módulos lógicos.

Estructura sugerida:

```
AutoClicker-Portable-v3.0/
│
├── Ejecutar.bat
├── AutoClicker.ps1
├── config.json
│
├── Modules/
│
├── Core.ps1
│
├── Mouse.ps1
│
├── Coordinates.ps1
│
├── Automation.ps1
│
├── Profiles.ps1
│
├── Statistics.ps1
│
└── Validation.ps1
│
├── UI/
│
├── MainWindow.xaml
│
├── Settings.xaml
│
├── Coordinates.xaml
│
└── Profiles.xaml
│
├── Profiles/
│
└── Logs/
```

La aplicación debe poder ejecutarse desde una unidad USB o cualquier carpeta.

Si se decide entregar un único archivo PS1, incluir todos los módulos en el mismo archivo sin perder la organización interna.

## 14. LANZADOR BAT

Crear Ejecutar.bat con las siguientes características:

- Detectar permisos de administrador.
- Solicitar elevación mediante UAC cuando sea necesario.
- Conservar la ruta original del proyecto.
- Ejecutar PowerShell con los parámetros adecuados.
- No cerrar silenciosamente ante errores.
- Mostrar mensajes comprensibles.
- Permitir iniciar desde rutas que contengan espacios.

## 15. CALIDAD Y VALIDACIÓN

Antes de entregar el proyecto:

- Revisar sintaxis PowerShell 5.1.
- Revisar referencias a funciones.
- Validar archivos JSON.
- Validar las coordenadas.
- Revisar la gestión de errores.
- Comprobar la liberación del mouse.
- Comprobar los atajos.
- Comprobar la ejecución multipunto.
- Comprobar la persistencia de perfiles.
- Evitar variables sin inicializar.
- Evitar funciones duplicadas.
- Evitar dependencias innecesarias.
- No afirmar que el código fue probado en Windows si no se ejecutó realmente.

## 16. FORMA DE ENTREGA

Entregar:

- Resumen de novedades.
- Estructura de carpetas.
- Código completo.
- Archivos XAML necesarios.
- Lanzador BAT.
- Instrucciones de instalación portable.
- Instrucciones de ejecución.
- Manual breve.
- Lista de pruebas recomendadas.
- Si el código es extenso, dividirlo en secciones numeradas.

Cada sección debe indicar exactamente dónde comienza y dónde termina.

No omitir funciones ni reemplazar bloques con frases como "continúa igual que antes".

No entregar fragmentos incompatibles entre sí.

La versión final debe ser coherente y ejecutable como un proyecto completo.

## 17. FILOSOFÍA DEL PROYECTO

Priorizar:

- Estabilidad.
- Precisión temporal.
- Compatibilidad multipantalla.
- Facilidad de uso.
- Portabilidad.
- Seguridad.
- Mantenimiento.

No sacrificar funcionalidades existentes por añadir características visuales.

El resultado debe ser una herramienta de automatización de escritorio confiable, transparente y completamente controlada por el usuario.

- Nombre oficial: AutoClicker Portable v3.0.

---

## Cobertura en la implementación v3.0

| Sección del prompt | Implementación |
|---|---|
| 2. Compatibilidad | Windows 10/11, PS 5.1 (motor C# compatible con C# 5), x64/x86, portable, sin red, BAT con UAC |
| 3. Interfaz gráfica | WPF con temas, panel de estado, contadores, tiempos, botones grandes, confirmaciones; motor en hilo propio |
| 4. Motor | Botones izq/der/central, sencillo/doble, intervalos predefinidos y personalizados (coma o punto), ciclos, clics, duración, espera inicial, Stopwatch, compensación, cadencia fija opcional |
| 5. Seguridad | F6/F7/F8 globales y configurables, liberación de botones, confirmación de ejecución infinita, tope de ciclos, validación de coordenadas por monitor |
| 6–8. Coordenadas y editor visual | Captura con clic o F9, posición actual, manual, editar, eliminar, duplicar, renombrar, ordenar, activar/desactivar, probar sin clic; mapa del escritorio virtual con monitores y puntos |
| 7. Multimonitor | Métricas del escritorio virtual, monitores con coordenadas negativas, DPI Per-Monitor-V2 |
| 9. Perfiles | JSON con crear/renombrar/duplicar/eliminar/exportar/importar validado |
| 10. Programación | Inmediato, con espera, por duración, por ciclos, parada automática; sin ejecución oculta ni persistencia |
| 11. Estadísticas | Contadores en vivo, sessions.csv, exportación CSV, registro sin datos privados |
| 12. Configuración | Tema, atajos, predeterminados, carpetas, restaurar, guardado automático |
| 13. Arquitectura | `App/Modules/*.ps1`, `App/UI/*.xaml`, `Profiles/`, `Logs/` (+ `Engine.cs`, `Cli.ps1`, `Gui.ps1`) |
| 14. Lanzador | `Ejecutar.bat` (UAC opcional, rutas con espacios, mensajes de error, no se cierra en silencio) + `Ejecutar-CLI.bat` |
| 15. Calidad | `App/tests/Run-Tests.ps1`, PSScriptAnalyzer, CI en Windows; ver [TESTING.md](TESTING.md) |
| Ampliación | AppDeb (Linux) y AppMac (macOS) con el mismo esquema de perfiles; capa de seguridad `Security/` (capas 1–5) |
