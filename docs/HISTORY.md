# Historia del proyecto

Resumen elaborado a partir de los registros de desarrollo originales (conversaciones y documento de la v2.3) y de los
scripts de cada versión.

| Versión | Contenido | Limitaciones detectadas |
|---|---|---|
| **AutoClick (binario antiguo)** | Programa de terceros configurado con `AutoClick.ini` (botón, clic sencillo, intervalo h/m/s/ms, contador, teclas F3/F4). | Binario cerrado; se revisó en VirusTotal antes de decidir reemplazarlo por un script propio y auditable. |
| **v0** | `AutoClicker.ps1` + `Ejecutar.bat` con UAC. Clic izquierdo/derecho, doble clic, posición actual o coordenadas, intervalo en ms, cantidad o modo infinito. | Parada con Ctrl+C; sin configuración persistente. |
| **v1 / v2.0** | Menú numérico (ENTER confirma, 0 regresa), `config.json`, velocidades predefinidas, multipunto, teclas de parada. | Captura de coordenadas manual. |
| **v2.1** | Captura visual de coordenadas haciendo clic. | Supone monitor principal en 0,0. |
| **v2.2** | Escritorio virtual (`SM_XVIRTUALSCREEN…`), validación de coordenadas, monitores con coordenadas negativas. | "time error": intervalos interpretados de forma incorrecta (confusión ms/s y decimales). |
| **v2.3** | Intervalos decimales con coma o punto, `Stopwatch`, espera inicial, doble clic configurable, F6/F7/F8, probar posición sin clic. | Consola únicamente; la espera inicial no respetaba la parada (`$stop.Value` sobre un booleano); conciencia DPI solo de sistema; sin perfiles. |
| **v3.0** | GUI WPF y CLI completas, motor C# en hilo propio, DPI por monitor, administrador y mapa visual de puntos, perfiles JSON, programación, estadísticas CSV, integridad SHA-256; versiones Linux y macOS; capa de seguridad separada; CI en 3 sistemas. | Ver [ARCHITECTURE.md § Limitaciones](ARCHITECTURE.md#7-limitaciones-conocidas). |

## Correcciones de la v2.3 incorporadas en la v3.0

- La parada durante la espera inicial ahora funciona (estado compartido real entre el motor y la interfaz).
- La espera usa un reloj monotónico y solo acumula tiempo no pausado; no depende de la suma de `Start-Sleep`.
- Los clics usan `SendInput` (en lugar de `mouse_event`, obsoleto) y se verifica la posición del cursor antes de cada clic.
- Las coordenadas se validan contra los **monitores reales**, no solo contra el rectángulo envolvente.
- Al detener se liberan los botones del mouse.
- `config.json` se escribe de forma atómica y se repara si está dañado.
