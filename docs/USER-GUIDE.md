# AutoClicker Secure Portable v3.0 — Manual breve

> Automatización de clics transparente y bajo su control. Sin instalación obligatoria, sin conexión a Internet,
> sin inicio automático. Detenga cualquier ejecución con **F6**, pause con **F7** o use **F8** (emergencia).

## 1. Instalación portable

| Sistema | Pasos |
|---|---|
| **Windows 10/11** | Descomprima la carpeta en cualquier ubicación (también USB). No mueva archivos sueltos: `Modules`, `UI` y `AutoClicker.ps1` deben quedar juntos. |
| **Linux** | Descomprima el `.tar.gz`. Requiere `python3` (3.8+), `python3-tk` y `libxtst6` (presentes en la mayoría de escritorios). Alternativa: `sudo apt install ./autoclicker-secure_3.0.0_all.deb`. |
| **macOS** | Instale Python 3 de python.org. Copie `AutoClicker Secure.app` a Aplicaciones o use la carpeta portable con `AutoClicker.command`. |

Datos que crea la aplicación (solo en su carpeta):

- Windows: `config.json`, `Profiles\`, `Logs\` junto a `AutoClicker.ps1`.
- Linux/macOS portable: `data/` junto al lanzador. Instalada: `~/.config/autoclicker-secure` (Linux) o
  `~/Library/Application Support/AutoClicker Secure` (macOS).

## 2. Ejecución

| | Interfaz gráfica | Consola (CLI) |
|---|---|---|
| Windows | `Ejecutar.bat` (pide UAC; `Ejecutar.bat sinadmin` para no elevar) | `Ejecutar-CLI.bat` |
| Linux | `./autoclicker.sh` o `autoclicker-secure` | `./autoclicker.sh menu` |
| macOS | `AutoClicker Secure.app` o `AutoClicker.command` | `./AutoClicker.command menu` |

**¿Por qué pide administrador en Windows?** Solo hace falta para hacer clic en ventanas que se ejecutan como administrador
(Windows bloquea la entrada de procesos con menos privilegios). Si no lo necesita, use `sinadmin`.

**Permisos en macOS:** *Ajustes del Sistema → Privacidad y seguridad → Accesibilidad*: active la app (o *Terminal* si usa el
`.command`). Para los atajos globales F6/F7/F8 active también *Monitorización de entrada*. Sin estos permisos macOS
descarta los clics sin mostrar error.

## 3. Uso paso a paso (GUI)

1. **Perfil**: elija uno arriba a la derecha (*Trabajo*, *Navegacion*, *Pruebas* o el suyo).
2. **Puntos**:
   - **Capturar ▾** → *Capturar clic*: la ventana se minimiza; haga clic en la posición o pulse **F9** (F9 registra la
     posición **sin** hacer clic sobre la aplicación de abajo). ESC cancela.
   - **Capturar ▾** → *Capturar arrastre*: arrastre con el ratón del inicio al fin, o pulse clic/F9 en el inicio y después
     en el fin. Se guarda como arrastre de 300 ms (editable).
   - **Capturar ▾** → *Capturar macro*: graba en secuencia sus clics y arrastres con el tiempo entre ellos (F9 = posición
     sin clic). **ESC** termina y guarda. Cada acción se convierte en un punto (clic o arrastre con su duración) y la pausa
     hasta la siguiente queda como su *retardo propio*; el último usa el intervalo del perfil, así que el ciclo se repite.
     Solo se graba el botón izquierdo; el botón del perfil decide con cuál se reproduce.
   - *Usar posición actual (en 3 s)*: coloque el cursor y espere.
   - **Agregar manual ▾** → *Clic* `X,Y` o *Arrastre* `X1,Y1,X2,Y2` (se admiten negativos: monitores a la izquierda o arriba).
   - **Eliminar ▾**: *punto actual*, *puntos seleccionados* (marque varios con Ctrl o Mayús + clic) o *todos los
     puntos*, siempre con confirmación. En la CLI: *Puntos → Eliminar* (uno, varios por número o todos).
   - En **Punto seleccionado** edite nombre, coordenadas, acción (*Clic* o *Arrastre* con Fin X, Fin Y y Duración), retardo
     propio y estado. Los iconos de arriba son: **Guardar**, Duplicar, Activar/desactivar, Subir, Bajar y Probar posición
     (pase el ratón por encima para ver su nombre). El panel se desplaza si no cabe.
   - *Probar posición* (icono de diana) mueve el cursor sin hacer clic.
   - **Desfase en arrastres repetidos**: cada arrastre pulsa en una coordenada fija de la pantalla. Si lo que se arrastra
     (una ventana, un icono) no queda exactamente donde empieza el siguiente arrastre, lo toma por otro sitio y la
     diferencia se acumula en cada ciclo. Haga coincidir el fin de un arrastre con el inicio del siguiente. El **mapa** muestra los monitores y los puntos (verde = activo,
     gris = inactivo, azul = seleccionado; el punto naranja es el cursor).
3. **Ejecución**: intervalo (predefinido o personalizado en s/ms, con coma o punto), inicio inmediato o con espera,
   botón, doble clic, límites (ciclos, clics, duración) y modo de precisión. Los cambios se guardan solos.
4. Pulse **Simular** para comprobar el recorrido sin clics y después **Iniciar**.
5. Durante la ejecución verá estado, ciclos, clics, tiempo transcurrido y restante, punto actual y una barra con el tiempo
   hasta la siguiente acción. **Detener** está siempre disponible.

### Conceptos

- **Ciclo** = un recorrido por todos los puntos activos, en orden.
- **Intervalo** = tiempo entre un clic y el siguiente. Cada punto puede tener un **retardo propio** que lo sustituye.
- **Pausa entre ciclos** = tiempo extra al terminar cada ciclo.
- **Duración máxima** = tiempo activo; no cuenta pausas ni la espera inicial.
- **Intervalo tras clic** (predeterminado): el intervalo empieza cuando termina el clic.
  **Cadencia fija**: los clics se programan a intervalos exactos y se compensa el tiempo de cada operación.
- **Sin límites**: requiere confirmación; aun así se detiene al llegar al *tope de seguridad de ciclos* (Configuración).

## 4. Consola (CLI)

Menú: escriba el número y pulse ENTER; **0** regresa o sale. Durante una ejecución: **Q**/ESC detiene, **P**/espacio pausa
(además de F6/F7/F8).

Comandos no interactivos (útiles para scripts):

```text
Windows:  AutoClicker.ps1 -Command run -ProfileName Pruebas -Cycles 5 -Interval 0,5 [-Immediate] [-Yes]
          AutoClicker.ps1 -Command simulate -ProfileName Trabajo -Duration 10
          AutoClicker.ps1 -Command add-point -ProfileName Trabajo -Name Aceptar -X -1200 -Y 400
          AutoClicker.ps1 -Command export-stats -OutFile C:\temp\stats.csv      (help: lista completa)
Linux/macOS:
          autoclicker.sh run -p Pruebas --cycles 5 --interval 0,5 [--immediate] [--yes]
          autoclicker.sh simulate -p Trabajo --duration 10
          autoclicker.sh points add -p Trabajo -n Aceptar -x 300 -y 400
          autoclicker.sh profiles export Trabajo ~/trabajo.json
          autoclicker.sh stats export -o ~/stats.csv          (--help: lista completa)
```

Códigos de salida: 0 correcto · 1 error · 2 argumentos inválidos (p. ej. ejecución sin límites sin `-Yes`/`--yes`).

## 5. Perfiles

Pestaña **Perfiles**: activar, crear, renombrar, duplicar, eliminar, exportar e importar (`.json`). Al importar se valida
todo el archivo; si algún punto queda fuera de sus monitores actuales se importa **desactivado**. Hay ejemplos en la
carpeta `Ejemplos` (Windows) o `shared/profiles` del repositorio.

## 6. Configuración

Tema, atajos (deben ser tres teclas distintas), valores predeterminados para perfiles nuevos, tope de ciclos,
confirmación de ejecución infinita, verificación de posición, verificación de integridad al iniciar, nivel de registro,
carpetas de perfiles y registros (relativas o absolutas), y *Restaurar predeterminados* (no borra perfiles).

## 7. Estadísticas, registro e integridad

- Cada sesión se guarda en `Logs/sessions.csv` (inicio, fin, perfil, ciclos, clics, tiempos, motivo). *Exportar
  estadísticas CSV* crea una copia (separador `;`, se abre bien en Excel en español).
- El registro diario `Logs/autoclicker-AAAAMMDD.log` contiene solo eventos del programa: **nunca** títulos de ventanas,
  nombres de documentos ni contenido de otras aplicaciones.
- Los paquetes oficiales incluyen `integrity.sha256`. La aplicación lo verifica al iniciar y avisa si algún archivo fue
  modificado. También: *Configuración → Verificar integridad* o `-Command verify` / `autoclicker.sh verify`.

## 8. Solución de problemas

| Síntoma | Solución |
|---|---|
| Windows: "la ejecución de scripts está deshabilitada" | Use siempre `Ejecutar.bat` (aplica `Bypass` solo a ese proceso). Si descargó un .zip, puede *Desbloquear* el archivo en Propiedades antes de extraer. |
| Windows: el clic no llega a una ventana de administrador | Inicie con `Ejecutar.bat` aceptando UAC. |
| Coordenadas desplazadas en monitores con distinta escala | Vuelva a capturar los puntos con la v3.0 (usa DPI por monitor). Evite mezclar puntos capturados con versiones antiguas. |
| Linux: "falta Tk" | `sudo apt install python3-tk`. |
| Linux Wayland: no hace clic | Inicie sesión en "Ubuntu en Xorg" o instale `ydotool` (servicio `ydotoold`) y elija el backend `ydotool` en Configuración. |
| macOS: no hace clic | Conceda Accesibilidad a la app o a Terminal (y a Python si se lo solicita) y reinicie la app. |
| "Punto fuera de los monitores" | Cambió la disposición de pantallas: edite o vuelva a capturar el punto. |
| El registro de integridad avisa de cambios | Si no editó la aplicación, descárguela de nuevo desde la fuente oficial. |
