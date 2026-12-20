# ============================================================================
# AutoClicker Secure Portable v3.0 - Modulo CLI
# Archivo: App/Modules/Cli.ps1
# 1) Menu interactivo: opciones numericas, ENTER confirma, 0 regresa/sale.
# 2) Comandos no interactivos (-Command) para scripts y pruebas.
# ============================================================================

Set-StrictMode -Version 2.0

# ----------------------------------------------------------------------------
# UTILIDADES DE CONSOLA
# ----------------------------------------------------------------------------

function Write-AcTitle {
    param([string]$Text)
    Write-Host ''
    Write-Host ('=' * 60) -ForegroundColor Cyan
    Write-Host ("  $Text") -ForegroundColor Cyan
    Write-Host ('=' * 60) -ForegroundColor Cyan
}

function Clear-AcScreen { try { Clear-Host } catch { Write-Verbose 'Clear-Host no disponible' } }

function Wait-AcEnter { Write-Host ''; [void](Read-Host 'Presiona ENTER para continuar') }

function Read-AcChoice {
    <# Lee una opcion numerica valida. ENTER vacio repite la pregunta. #>
    param([int]$Max, [string]$Prompt = 'Selecciona una opcion')
    while ($true) {
        $raw = Read-Host $Prompt
        $n = 0
        if ([int]::TryParse(([string]$raw).Trim(), [ref]$n) -and $n -ge 0 -and $n -le $Max) { return $n }
        Write-Host "  Opcion invalida. Escribe un numero entre 0 y $Max y pulsa ENTER." -ForegroundColor Yellow
    }
}

function Read-AcInt {
    param([string]$Prompt, [long]$Min, [long]$Max, [Nullable[long]]$Default)
    while ($true) {
        $suffix = if ($null -ne $Default) { " [$Default]" } else { '' }
        $raw = Read-Host "$Prompt ($Min a $Max)$suffix"
        if ([string]::IsNullOrWhiteSpace($raw) -and $null -ne $Default) { return [long]$Default }
        $n = 0L
        if ([long]::TryParse($raw.Trim(), [ref]$n) -and $n -ge $Min -and $n -le $Max) { return $n }
        Write-Host '  Valor invalido.' -ForegroundColor Yellow
    }
}

function Read-AcText {
    param([string]$Prompt, [string]$Default, [switch]$AsName)
    while ($true) {
        $suffix = if ($Default) { " [$Default]" } else { '' }
        $raw = Read-Host "$Prompt$suffix"
        if ([string]::IsNullOrWhiteSpace($raw)) {
            if ($Default) { return $Default }
            if (-not $AsName) { return '' }
        }
        elseif (-not $AsName -or (Test-AcName $raw)) { return $raw.Trim() }
        Write-Host '  Nombre invalido (1-60 caracteres, sin \ / : * ? " < > |).' -ForegroundColor Yellow
    }
}

function Confirm-AcAction {
    <# Confirmacion explicita para acciones importantes: escribir SI. #>
    param([string]$Message)
    Write-Host ''
    Write-Host "  $Message" -ForegroundColor Yellow
    return ((Read-Host '  Escribe SI para confirmar') -ceq 'SI')
}

function Read-AcIntervalInteractive {
    param([int]$Current)
    Write-Host ''
    $i = 1
    $keys = @($script:AcIntervalPresets.Keys)
    foreach ($k in $keys) { Write-Host ("  [{0}] {1}" -f $i, $k); $i++ }
    Write-Host ("  [{0}] Personalizado en segundos (acepta 0,25 o 0.25)" -f $i)
    Write-Host ("  [{0}] Personalizado en milisegundos" -f ($i + 1))
    Write-Host '  [0] Regresar'
    $c = Read-AcChoice -Max ($i + 1)
    if ($c -eq 0) { return $null }
    if ($c -le $keys.Count) { return [int]$script:AcIntervalPresets[$keys[$c - 1]] }
    $unit = if ($c -eq $i) { 's' } else { 'ms' }
    while ($true) {
        $raw = Read-Host ("  Intervalo en {0} (actual {1})" -f $unit, (Format-AcInterval $Current))
        $ms = ConvertTo-AcIntervalMs -Text $raw -Unit $unit
        if ($null -ne $ms) {
            if ($ms -lt 50) { Write-Host '  Aviso: intervalos menores a 50 ms pueden saturar la aplicacion destino.' -ForegroundColor Yellow }
            return $ms
        }
        Write-Host '  Valor invalido (minimo 10 ms, maximo 24 h).' -ForegroundColor Yellow
    }
}

# ----------------------------------------------------------------------------
# EJECUCION CON MONITOR EN CONSOLA
# ----------------------------------------------------------------------------

function Invoke-AcCliRun {
    <# Ejecuta el plan mostrando el estado en vivo. Devuelve el registro de sesion. #>
    param([Parameter(Mandatory)]$Plan, [switch]$AssumeYes)
    $cfg = Get-AcConfig
    $errors = @(Get-AcPlanErrors $Plan)
    if ($errors.Count -gt 0) {
        Write-Host ('  No se puede iniciar: ' + ($errors -join ' ')) -ForegroundColor Red
        return $null
    }
    if ((Test-AcPlanIsInfinite $Plan) -and $cfg.ConfirmInfinite -and -not $AssumeYes) {
        if (-not (Confirm-AcAction "EJECUCION CONTINUA sin limite (tope de seguridad: $($cfg.SafetyMaxCycles) ciclos).")) { return $null }
    }

    Write-Host ''
    Write-Host ("  {0}={1}  {2}={3}  {4}={5}  |  Q o Ctrl+C = detener" -f $cfg.Hotkeys.Stop, 'Detener', $cfg.Hotkeys.Pause, 'Pausa', $cfg.Hotkeys.Emergency, 'Emergencia') -ForegroundColor DarkCyan
    if ($Plan.DryRun) { Write-Host '  MODO SIMULACION: el cursor se mueve pero NO se hace clic.' -ForegroundColor Magenta }

    $consoleKeys = $true
    $oldCtrlC = $false
    try { $oldCtrlC = [Console]::TreatControlCAsInput; [Console]::TreatControlCAsInput = $true } catch { $consoleKeys = $false }

    $engine = Start-AcAutomation -Plan $Plan -Mode 'CLI'
    try {
        while ($engine.IsBusy) {
            Start-Sleep -Milliseconds 200
            Receive-AcEngineEvents
            $s = Get-AcEngineSnapshot
            $line = ("  [{0}] Ciclos {1} | Clics {2} | Punto: {3} | Siguiente en {4:N2} s | Transcurrido {5} | Restante {6}" -f `
                    $s.StateText, $s.Cycles, $s.Clicks, $s.CurrentPoint, ($s.RemainingMs / 1000.0), $s.Elapsed, $s.Remaining)
            $width = 119
            try { $width = [Console]::WindowWidth - 1 } catch { Write-Verbose 'Ancho de consola no disponible' }
            if ($line.Length -gt $width) { $line = $line.Substring(0, $width) }
            Write-Host ("`r" + $line.PadRight($width)) -NoNewline

            if ($consoleKeys) {
                try {
                    while ([Console]::KeyAvailable) {
                        $k = [Console]::ReadKey($true)
                        $ctrlC = ($k.Key -eq [ConsoleKey]::C -and ($k.Modifiers -band [ConsoleModifiers]::Control))
                        if ($ctrlC -or $k.Key -eq [ConsoleKey]::Q -or $k.Key -eq [ConsoleKey]::Escape) { Stop-AcAutomation -Reason 'Detenido desde la consola' }
                        elseif ($k.Key -eq [ConsoleKey]::P -or $k.Key -eq [ConsoleKey]::Spacebar) { Switch-AcAutomationPause }
                    }
                }
                catch { $consoleKeys = $false }
            }
        }
    }
    finally {
        if ($engine.IsBusy) { Stop-AcAutomation -Reason 'Interrumpido'; [void]$engine.Join(2000) }
        Clear-AcMouseButtons
        if ($consoleKeys) { try { [Console]::TreatControlCAsInput = $oldCtrlC } catch { Write-Verbose 'restaurar Ctrl+C' } }
        Write-Host ''
    }

    $rec = Complete-AcSession
    $s = Get-AcEngineSnapshot
    Write-AcTitle 'AUTOMATIZACION FINALIZADA'
    Write-Host ("  Motivo:     {0}" -f $s.EndReason)
    Write-Host ("  Ciclos:     {0}" -f $s.Cycles)
    Write-Host ("  Clics:      {0}" -f $s.Clicks)
    if ($s.Skipped -gt 0) { Write-Host ("  Omitidos:   {0}" -f $s.Skipped) -ForegroundColor Yellow }
    Write-Host ("  Tiempo:     {0} activo / {1} total" -f (Format-AcDuration $s.ActiveSeconds), (Format-AcDuration $s.WallSeconds))
    if ($s.LastError) { Write-Host ("  Error:      {0}" -f $s.LastError) -ForegroundColor Red }
    return $rec
}

# ----------------------------------------------------------------------------
# MENUS
# ----------------------------------------------------------------------------

function Show-AcHeader {
    $p = Get-AcCurrentProfile
    $cfg = Get-AcConfig
    $vd = Get-AcVirtualDesktop
    $active = @($p.Points | Where-Object { $_.Enabled }).Count
    Write-AcTitle "$script:AcProduct v$script:AcVersion  (CLI)"
    Write-Host ("  Perfil activo : {0}" -f $p.Name)
    Write-Host ("  Intervalo     : {0}   Espera inicial: {1}   Inicio: {2}" -f (Format-AcInterval $p.IntervalMs), (Format-AcInterval $p.InitialDelayMs), $(if ($p.StartMode -eq 'Immediate') { 'inmediato' } else { 'con espera' }))
    Write-Host ("  Boton         : {0}   Tipo: {1}   Cadencia: {2}" -f $script:AcButtonNames[$p.Button], $(if ($p.DoubleClick) { 'doble clic' } else { 'clic sencillo' }), $(if ($p.TimingMode -eq 'FixedRate') { 'fija' } else { 'intervalo tras clic' }))
    Write-Host ("  Limites       : ciclos {0} | clics {1} | duracion {2}" -f $(if ($p.MaxCycles -gt 0) { $p.MaxCycles } else { 'infinito' }), $(if ($p.MaxClicks -gt 0) { $p.MaxClicks } else { '-' }), $(if ($p.MaxDurationSec -gt 0) { Format-AcDuration $p.MaxDurationSec } else { '-' }))
    Write-Host ("  Puntos        : {0} activos de {1}" -f $active, $p.Points.Count)
    Write-Host ("  Escritorio    : X {0}..{1}  Y {2}..{3}" -f $vd.Left, $vd.Right, $vd.Top, $vd.Bottom)
    Write-Host ("  Atajos        : {0} detener | {1} pausa | {2} emergencia" -f $cfg.Hotkeys.Stop, $cfg.Hotkeys.Pause, $cfg.Hotkeys.Emergency)
    Write-Host ''
}

function Show-AcPointList {
    $p = Get-AcCurrentProfile
    if ($p.Points.Count -eq 0) { Write-Host '  (sin puntos registrados)' -ForegroundColor DarkGray; return }
    Write-Host ('  {0,-4} {1,-24} {2,8} {3,8} {4,-7} {5,-10} {6}' -f '#', 'Nombre', 'X', 'Y', 'Activo', 'Retardo', 'Monitor / accion')
    foreach ($pt in $p.Points) {
        $color = if ($pt.Enabled) { 'Gray' } else { 'DarkGray' }
        $name = if ($pt.Name.Length -gt 24) { $pt.Name.Substring(0, 23) + '~' } else { $pt.Name }
        Write-Host ('  {0,-4} {1,-24} {2,8} {3,8} {4,-7} {5,-10} {6}' -f $pt.Order, $name, $pt.X, $pt.Y, $pt.EnabledText, $pt.DelayText, ((Get-AcMonitorLabel $pt.X $pt.Y) + $(if ($pt.IsSwipe) { ' | ' + $pt.ActionText } else { '' }))) -ForegroundColor $color
    }
}

function Select-AcPointInteractive {
    $p = Get-AcCurrentProfile
    if ($p.Points.Count -eq 0) { Write-Host '  No hay puntos.' -ForegroundColor Yellow; return $null }
    Show-AcPointList
    $n = Read-AcInt -Prompt '  Numero del punto (0 = cancelar)' -Min 0 -Max $p.Points.Count
    if ($n -eq 0) { return $null }
    return $p.Points[[int]$n - 1]
}

function Invoke-AcPointsMenu {
    while ($true) {
        Clear-AcScreen
        Write-AcTitle 'ADMINISTRADOR DE PUNTOS'
        Show-AcPointList
        Write-Host ''
        Write-Host '  [1] Capturar posicion haciendo clic'
        Write-Host '  [2] Guardar posicion actual del cursor'
        Write-Host '  [3] Introducir coordenadas manualmente'
        Write-Host '  [4] Editar coordenadas / retardo'
        Write-Host '  [5] Renombrar'
        Write-Host '  [6] Activar / desactivar'
        Write-Host '  [7] Duplicar'
        Write-Host '  [8] Subir en el orden'
        Write-Host '  [9] Bajar en el orden'
        Write-Host '  [10] Eliminar (uno, varios o todos)'
        Write-Host '  [11] Probar posicion (mueve el cursor, sin clic)'
        Write-Host '  [12] Capturar macro (clics y arrastres con sus tiempos)'
        Write-Host '  [0] Regresar'
        $c = Read-AcChoice -Max 12
        $p = Get-AcCurrentProfile
        try {
            switch ($c) {
                0 { return }
                1 {
                    $vd = Get-AcVirtualDesktop
                    Write-Host ''
                    Write-Host '  Mueve el cursor y haz CLIC IZQUIERDO o pulsa F9 (sin clic) para capturar. ESC cancela.' -ForegroundColor Cyan
                    Write-Host ("  Escritorio virtual: X {0}..{1}  Y {2}..{3}" -f $vd.Left, $vd.Right, $vd.Top, $vd.Bottom)
                    $pos = Wait-AcClickCapture
                    if ($null -eq $pos) { Write-Host '  Captura cancelada.' -ForegroundColor Yellow; Wait-AcEnter; break }
                    Write-Host ("  Capturado: X={0} Y={1} ({2})" -f $pos.X, $pos.Y, (Get-AcMonitorLabel $pos.X $pos.Y)) -ForegroundColor Green
                    $name = Read-AcText -Prompt '  Nombre del punto' -Default (Get-AcNextPointName $p.Points) -AsName
                    Add-AcPoint $p (New-AcPoint -Name $name -X $pos.X -Y $pos.Y)
                    Save-AcCurrentProfile; Wait-AcEnter
                }
                2 {
                    $pos = Get-AcCursorPosition
                    Write-Host ("  Posicion actual: X={0} Y={1}" -f $pos.X, $pos.Y)
                    $name = Read-AcText -Prompt '  Nombre del punto' -Default (Get-AcNextPointName $p.Points) -AsName
                    Add-AcPoint $p (New-AcPoint -Name $name -X $pos.X -Y $pos.Y)
                    Save-AcCurrentProfile; Wait-AcEnter
                }
                3 {
                    $vd = Get-AcVirtualDesktop
                    $x = Read-AcInt -Prompt '  Coordenada X' -Min $vd.Left -Max $vd.Right
                    $y = Read-AcInt -Prompt '  Coordenada Y' -Min $vd.Top -Max $vd.Bottom
                    $name = Read-AcText -Prompt '  Nombre del punto' -Default (Get-AcNextPointName $p.Points) -AsName
                    Add-AcPoint $p (New-AcPoint -Name $name -X ([int]$x) -Y ([int]$y))
                    Save-AcCurrentProfile; Wait-AcEnter
                }
                4 {
                    $pt = Select-AcPointInteractive
                    if ($null -eq $pt) { break }
                    $vd = Get-AcVirtualDesktop
                    $x = Read-AcInt -Prompt '  Nueva X' -Min $vd.Left -Max $vd.Right -Default $pt.X
                    $y = Read-AcInt -Prompt '  Nueva Y' -Min $vd.Top -Max $vd.Bottom -Default $pt.Y
                    $d = Read-AcInt -Prompt '  Retardo propio en ms (-1 = usar intervalo del perfil)' -Min -1 -Max 86400000 -Default $pt.DelayMs
                    Write-Host '  Accion: 1 = Clic   2 = Arrastre (pulsar, mover y soltar)'
                    $a = Read-AcInt -Prompt '  Accion' -Min 1 -Max 2 -Default $(if ($pt.IsSwipe) { 2 } else { 1 })
                    if ([int]$a -eq 2) {
                        $ex = Read-AcInt -Prompt '  Fin X del arrastre' -Min $vd.Left -Max $vd.Right -Default $(if ($pt.IsSwipe) { $pt.EndX } else { [int]$x })
                        $ey = Read-AcInt -Prompt '  Fin Y del arrastre' -Min $vd.Top -Max $vd.Bottom -Default $(if ($pt.IsSwipe) { $pt.EndY } else { [int]$y })
                        $ms = Read-AcInt -Prompt '  Duracion del arrastre en ms' -Min 50 -Max 5000 -Default $pt.SwipeMs
                        Set-AcPoint -ProfileObject $p -Id $pt.Id -X ([int]$x) -Y ([int]$y) -DelayMs ([int]$d) -Action Swipe -EndX ([int]$ex) -EndY ([int]$ey) -SwipeMs ([int]$ms) | Out-Null
                    }
                    else { Set-AcPoint -ProfileObject $p -Id $pt.Id -X ([int]$x) -Y ([int]$y) -DelayMs ([int]$d) -Action Click | Out-Null }
                    Save-AcCurrentProfile
                }
                5 {
                    $pt = Select-AcPointInteractive
                    if ($null -eq $pt) { break }
                    $name = Read-AcText -Prompt '  Nuevo nombre' -Default $pt.Name -AsName
                    Set-AcPoint -ProfileObject $p -Id $pt.Id -Name $name | Out-Null
                    Save-AcCurrentProfile
                }
                6 {
                    $pt = Select-AcPointInteractive
                    if ($null -eq $pt) { break }
                    Set-AcPoint -ProfileObject $p -Id $pt.Id -Enabled (-not $pt.Enabled) | Out-Null
                    Save-AcCurrentProfile
                }
                7 { $pt = Select-AcPointInteractive; if ($null -ne $pt) { Copy-AcPoint $p $pt.Id | Out-Null; Save-AcCurrentProfile } }
                8 { $pt = Select-AcPointInteractive; if ($null -ne $pt) { [void](Move-AcPoint $p $pt.Id -1); Save-AcCurrentProfile } }
                9 { $pt = Select-AcPointInteractive; if ($null -ne $pt) { [void](Move-AcPoint $p $pt.Id 1); Save-AcCurrentProfile } }
                10 {
                    Write-Host '  1 = Un punto   2 = Varios (numeros separados por comas)   3 = Todos'
                    $k = Read-AcInt -Prompt '  Opcion' -Min 1 -Max 3 -Default 1
                    if ([int]$k -eq 1) {
                        $pt = Select-AcPointInteractive
                        if ($null -ne $pt -and (Confirm-AcAction "Eliminar el punto '$($pt.Name)'.")) { [void](Remove-AcPoint $p $pt.Id); Save-AcCurrentProfile }
                    }
                    elseif ([int]$k -eq 2) {
                        $nums = @([regex]::Matches((Read-AcText -Prompt '  Numeros de los puntos (ej.: 1,3,5)'), '\d+') | ForEach-Object { [int]$_.Value })
                        $ids = @($p.Points | Where-Object { $nums -contains $_.Order } | ForEach-Object { $_.Id })
                        if ($ids.Count -gt 0 -and (Confirm-AcAction "Eliminar $($ids.Count) punto(s).")) { [void](Remove-AcPoints -ProfileObject $p -Ids $ids); Save-AcCurrentProfile }
                    }
                    elseif ($p.Points.Count -gt 0 -and (Confirm-AcAction "Eliminar TODOS los puntos ($($p.Points.Count)) del perfil.")) {
                        [void](Remove-AcPoints -ProfileObject $p -Ids @($p.Points | ForEach-Object { $_.Id })); Save-AcCurrentProfile
                    }
                }
                12 {
                    Write-Host ''
                    Write-Host '  Haz clics y arrastres en secuencia; F9 = posicion sin clic. ESC termina y guarda.' -ForegroundColor Cyan
                    $pts = Wait-AcMacroCapture
                    if ($pts.Count -eq 0) { Write-Host '  Macro sin acciones.' -ForegroundColor Yellow }
                    foreach ($q in $pts) {
                        $q.Name = Get-AcNextPointName $p.Points; Add-AcPoint $p $q
                        Write-Host ('  {0} ({1},{2}) {3} | retardo {4}' -f $q.Name, $q.X, $q.Y, $q.ActionText, $q.DelayText)
                    }
                    if ($pts.Count -gt 0) { Save-AcCurrentProfile }
                    Wait-AcEnter
                }
                11 {
                    $pt = Select-AcPointInteractive
                    if ($null -eq $pt) { break }
                    $ok = Set-AcCursorPosition -X $pt.X -Y $pt.Y
                    Write-Host ("  Cursor en ({0},{1}). Verificado: {2}. No se genero ningun clic." -f $pt.X, $pt.Y, $ok) -ForegroundColor Green
                    Wait-AcEnter
                }
            }
        }
        catch {
            Write-Host ("  Error: {0}" -f $_.Exception.Message) -ForegroundColor Red
            Write-AcLog -Level Error -Message $_.Exception.Message
            Wait-AcEnter
        }
    }
}

function Invoke-AcProfilesMenu {
    while ($true) {
        Clear-AcScreen
        Write-AcTitle 'PERFILES'
        $list = @(Get-AcProfileList)
        $current = (Get-AcCurrentProfile).Name
        $i = 1
        foreach ($l in $list) {
            $mark = if ($l.Name -ieq $current) { '*' } else { ' ' }
            $valid = if ($l.Valid) { '' } else { '  [INVALIDO]' }
            Write-Host ("  {0} {1,2}. {2,-30} {3,3} puntos{4}" -f $mark, $i, $l.Name, $l.Points, $valid)
            $i++
        }
        Write-Host ''
        Write-Host '  [1] Seleccionar perfil activo'
        Write-Host '  [2] Crear perfil'
        Write-Host '  [3] Renombrar'
        Write-Host '  [4] Duplicar'
        Write-Host '  [5] Eliminar'
        Write-Host '  [6] Exportar a archivo JSON'
        Write-Host '  [7] Importar desde archivo JSON'
        Write-Host '  [0] Regresar'
        $c = Read-AcChoice -Max 7
        try {
            if ($c -eq 0) { return }
            if ($c -in 1, 3, 4, 5, 6) {
                $n = Read-AcInt -Prompt '  Numero de perfil (0 = cancelar)' -Min 0 -Max $list.Count
                if ($n -eq 0) { continue }
                $sel = $list[[int]$n - 1].Name
            }
            switch ($c) {
                1 { Select-AcProfile $sel | Out-Null }
                2 {
                    $name = Read-AcText -Prompt '  Nombre del nuevo perfil' -AsName
                    if ($name) { New-AcProfile -Name $name | Out-Null; Select-AcProfile $name | Out-Null }
                }
                3 {
                    $new = Read-AcText -Prompt '  Nuevo nombre' -Default $sel -AsName
                    $r = Rename-AcProfile -Name $sel -NewName $new
                    if ($current -ieq $sel) { Select-AcProfile $r.Name | Out-Null }
                }
                4 { $r = Copy-AcProfile -Name $sel; Write-Host "  Creado: $($r.Name)" -ForegroundColor Green; Wait-AcEnter }
                5 {
                    if (Confirm-AcAction "Eliminar el perfil '$sel' y su archivo.") {
                        Remove-AcProfile -Name $sel
                        if ($current -ieq $sel) { Initialize-AcProfiles | Out-Null }
                    }
                }
                6 {
                    $default = Join-Path ([Environment]::GetFolderPath('MyDocuments')) (Get-AcProfileFileName $sel)
                    $path = Read-AcText -Prompt '  Ruta de destino' -Default $default
                    Export-AcProfile -Name $sel -Path $path | Out-Null
                    Write-Host "  Exportado a: $path" -ForegroundColor Green; Wait-AcEnter
                }
                7 {
                    $path = Read-AcText -Prompt '  Ruta del archivo JSON'
                    if ($path) {
                        $r = Import-AcProfile -Path $path.Trim('"')
                        Write-Host "  Importado: $($r.Profile.Name). Puntos desactivados (fuera de pantalla): $($r.DisabledPoints)" -ForegroundColor Green
                        Wait-AcEnter
                    }
                }
            }
        }
        catch {
            Write-Host ("  Error: {0}" -f $_.Exception.Message) -ForegroundColor Red
            Wait-AcEnter
        }
    }
}

function Invoke-AcExecutionMenu {
    while ($true) {
        Clear-AcScreen
        Show-AcHeader
        Write-AcTitle 'CONFIGURACION DE EJECUCION (perfil activo)'
        Write-Host '  [1] Intervalo entre clics'
        Write-Host '  [2] Espera inicial y modo de inicio'
        Write-Host '  [3] Boton del mouse'
        Write-Host '  [4] Clic sencillo / doble clic'
        Write-Host '  [5] Limites: ciclos, clics y duracion'
        Write-Host '  [6] Pausa adicional entre ciclos'
        Write-Host '  [7] Modo de cadencia'
        Write-Host '  [0] Regresar'
        $c = Read-AcChoice -Max 7
        $p = Get-AcCurrentProfile
        switch ($c) {
            0 { return }
            1 { $ms = Read-AcIntervalInteractive -Current $p.IntervalMs; if ($null -ne $ms) { $p.IntervalMs = $ms } }
            2 {
                Write-Host '  [1] Iniciar inmediatamente'
                Write-Host '  [2] Iniciar despues de una espera'
                Write-Host '  [0] Regresar'
                $m = Read-AcChoice -Max 2
                if ($m -eq 1) { $p.StartMode = 'Immediate' }
                elseif ($m -eq 2) {
                    $p.StartMode = 'Delayed'
                    $p.InitialDelayMs = [int](Read-AcInt -Prompt '  Espera inicial en segundos' -Min 0 -Max 3600 -Default ([int]($p.InitialDelayMs / 1000))) * 1000
                }
            }
            3 {
                Write-Host '  [1] Izquierdo  [2] Derecho  [3] Central  [0] Regresar'
                $b = Read-AcChoice -Max 3
                if ($b -gt 0) { $p.Button = @('Left', 'Right', 'Middle')[$b - 1] }
            }
            4 {
                Write-Host '  [1] Clic sencillo  [2] Doble clic  [0] Regresar'
                $t = Read-AcChoice -Max 2
                if ($t -eq 1) { $p.DoubleClick = $false }
                elseif ($t -eq 2) {
                    $p.DoubleClick = $true
                    $p.DoubleClickGapMs = [int](Read-AcInt -Prompt '  Separacion entre clics en ms (0 = simultaneo)' -Min 0 -Max 2000 -Default $p.DoubleClickGapMs)
                }
            }
            5 {
                $p.MaxCycles = Read-AcInt -Prompt '  Cantidad de ciclos (0 = sin limite)' -Min 0 -Max 1000000000 -Default $p.MaxCycles
                $p.MaxClicks = Read-AcInt -Prompt '  Cantidad maxima de clics (0 = sin limite)' -Min 0 -Max 1000000000 -Default $p.MaxClicks
                $p.MaxDurationSec = Read-AcInt -Prompt '  Duracion maxima en segundos (0 = sin limite)' -Min 0 -Max 604800 -Default ([long]$p.MaxDurationSec)
            }
            6 { $p.CyclePauseMs = [int](Read-AcInt -Prompt '  Pausa extra al terminar cada ciclo, en ms' -Min 0 -Max 86400000 -Default $p.CyclePauseMs) }
            7 {
                Write-Host '  [1] Intervalo tras clic (el intervalo empieza al terminar el clic)'
                Write-Host '  [2] Cadencia fija (compensa la duracion del clic, sin deriva)'
                Write-Host '  [0] Regresar'
                $t = Read-AcChoice -Max 2
                if ($t -eq 1) { $p.TimingMode = 'AfterClick' } elseif ($t -eq 2) { $p.TimingMode = 'FixedRate' }
            }
        }
        Save-AcCurrentProfile
    }
}

function Invoke-AcPositionMonitor {
    Clear-AcScreen
    Write-AcTitle 'POSICION ACTUAL DEL CURSOR (ENTER o 0 para regresar, G para guardar)'
    $vd = Get-AcVirtualDesktop
    Write-Host ("  Escritorio virtual: X {0}..{1}  Y {2}..{3}" -f $vd.Left, $vd.Right, $vd.Top, $vd.Bottom)
    Write-Host ''
    $live = $true
    while ($live) {
        $pos = Get-AcCursorPosition
        Write-Host ("`r  X: {0,6}   Y: {1,6}   {2,-30}" -f $pos.X, $pos.Y, (Get-AcMonitorLabel $pos.X $pos.Y)) -NoNewline
        try {
            if ([Console]::KeyAvailable) {
                $k = [Console]::ReadKey($true)
                if ($k.Key -eq [ConsoleKey]::Enter -or $k.KeyChar -eq '0' -or $k.Key -eq [ConsoleKey]::Escape) { $live = $false }
                elseif ($k.Key -eq [ConsoleKey]::G) {
                    Write-Host ''
                    $p = Get-AcCurrentProfile
                    $name = Read-AcText -Prompt '  Nombre del punto' -Default (Get-AcNextPointName $p.Points) -AsName
                    Add-AcPoint $p (New-AcPoint -Name $name -X $pos.X -Y $pos.Y)
                    Save-AcCurrentProfile
                    Write-Host '  Guardado.' -ForegroundColor Green
                }
            }
        }
        catch {
            # Consola sin soporte de teclas (ISE): una sola lectura
            Write-Host ''
            [void](Read-Host 'ENTER para regresar')
            $live = $false
        }
        Start-Sleep -Milliseconds 100
    }
    Write-Host ''
}

function Invoke-AcStatsMenu {
    while ($true) {
        Clear-AcScreen
        Write-AcTitle 'ESTADISTICAS'
        $sum = Get-AcStatisticsSummary
        Write-Host ("  Sesiones: {0}   Ciclos: {1}   Clics: {2}   Tiempo activo: {3}" -f $sum.Sessions, $sum.TotalCycles, $sum.TotalClicks, $sum.TotalTime)
        Write-Host ''
        foreach ($r in (@(Get-AcSessions) | Select-Object -Last 10)) {
            Write-Host ("  {0}  {1,-16} ciclos {2,6} clics {3,7}  {4}" -f $r.StartLocal, $r.Profile, $r.Cycles, $r.Clicks, $r.EndReason)
        }
        Write-Host ''
        Write-Host '  [1] Exportar a CSV'
        Write-Host '  [0] Regresar'
        $c = Read-AcChoice -Max 1
        if ($c -eq 0) { return }
        try {
            $default = Join-Path $script:AcPaths.LogsDir ('estadisticas-{0}.csv' -f (Get-Date).ToString('yyyyMMdd-HHmm'))
            $path = Read-AcText -Prompt '  Ruta del CSV' -Default $default
            Export-AcStatisticsCsv -Path $path.Trim('"') | Out-Null
            Write-Host "  Exportado: $path" -ForegroundColor Green
        }
        catch { Write-Host ("  Error: {0}" -f $_.Exception.Message) -ForegroundColor Red }
        Wait-AcEnter
    }
}

function Invoke-AcSettingsMenu {
    while ($true) {
        Clear-AcScreen
        $cfg = Get-AcConfig
        Write-AcTitle 'CONFIGURACION GENERAL'
        Write-Host ("  Tema: {0} | Atajos: {1}/{2}/{3} | Tope de ciclos: {4}" -f $cfg.Theme, $cfg.Hotkeys.Stop, $cfg.Hotkeys.Pause, $cfg.Hotkeys.Emergency, $cfg.SafetyMaxCycles)
        Write-Host ("  Predeterminados: {0}, espera {1}, boton {2}, doble {3}" -f (Format-AcInterval $cfg.Defaults.IntervalMs), (Format-AcInterval $cfg.Defaults.InitialDelayMs), $script:AcButtonNames[$cfg.Defaults.Button], $cfg.Defaults.DoubleClick)
        Write-Host ("  Confirmar infinito: {0} | Verificar posicion: {1} | Integridad al iniciar: {2}" -f $cfg.ConfirmInfinite, $cfg.VerifyPosition, $cfg.VerifyIntegrityOnStart)
        Write-Host ("  Perfiles: {0}" -f $script:AcPaths.ProfilesDir)
        Write-Host ("  Registros: {0}" -f $script:AcPaths.LogsDir)
        Write-Host ''
        Write-Host '  [1] Tema (oscuro/claro, aplica a la GUI)'
        Write-Host '  [2] Atajos de teclado'
        Write-Host '  [3] Valores predeterminados para perfiles nuevos'
        Write-Host '  [4] Limite de seguridad de ciclos'
        Write-Host '  [5] Confirmar ejecucion infinita (activar/desactivar)'
        Write-Host '  [6] Verificar posicion antes de cada clic (activar/desactivar)'
        Write-Host '  [7] Carpetas de perfiles y registros'
        Write-Host '  [8] Verificar integridad al iniciar (activar/desactivar)'
        Write-Host '  [9] Restaurar valores predeterminados'
        Write-Host '  [0] Regresar'
        $c = Read-AcChoice -Max 9
        try {
            switch ($c) {
                0 { return }
                1 { $cfg.Theme = if ($cfg.Theme -eq 'Dark') { 'Light' } else { 'Dark' } }
                2 {
                    $names = @($script:AcVirtualKeys.Keys)
                    Write-Host ('  Teclas disponibles: ' + ($names -join ', '))
                    foreach ($k in 'Stop', 'Pause', 'Emergency') {
                        $label = @{ Stop = 'Detener'; Pause = 'Pausar/Reanudar'; Emergency = 'Emergencia' }[$k]
                        $v = Read-AcText -Prompt "  Tecla para $label" -Default $cfg.Hotkeys.$k
                        if ($null -eq (ConvertTo-AcVirtualKey $v)) { throw "Tecla no valida: $v" }
                        $cfg.Hotkeys.$k = $v
                    }
                    $set = @($cfg.Hotkeys.Stop, $cfg.Hotkeys.Pause, $cfg.Hotkeys.Emergency) | Select-Object -Unique
                    if (@($set).Count -lt 3) { $cfg.Hotkeys = (Get-AcDefaultConfig).Hotkeys; throw 'Las tres teclas deben ser distintas; se restauraron F6/F7/F8.' }
                }
                3 {
                    $ms = Read-AcIntervalInteractive -Current $cfg.Defaults.IntervalMs
                    if ($null -ne $ms) { $cfg.Defaults.IntervalMs = $ms }
                    $cfg.Defaults.InitialDelayMs = [int](Read-AcInt -Prompt '  Espera inicial (s)' -Min 0 -Max 3600 -Default ([int]($cfg.Defaults.InitialDelayMs / 1000))) * 1000
                    Write-Host '  Boton: [1] Izquierdo [2] Derecho [3] Central'
                    $b = Read-AcChoice -Max 3
                    if ($b -gt 0) { $cfg.Defaults.Button = @('Left', 'Right', 'Middle')[$b - 1] }
                    $cfg.Defaults.DoubleClick = Confirm-AcAction 'Usar doble clic por defecto?'
                }
                4 { $cfg.SafetyMaxCycles = Read-AcInt -Prompt '  Tope de seguridad de ciclos' -Min 1 -Max 1000000000 -Default $cfg.SafetyMaxCycles }
                5 { $cfg.ConfirmInfinite = -not $cfg.ConfirmInfinite }
                6 { $cfg.VerifyPosition = -not $cfg.VerifyPosition }
                7 {
                    $cfg.ProfilesDir = Read-AcText -Prompt '  Carpeta de perfiles (relativa a la app o absoluta)' -Default $cfg.ProfilesDir
                    $cfg.LogsDir = Read-AcText -Prompt '  Carpeta de registros' -Default $cfg.LogsDir
                    Update-AcDataPaths
                    Initialize-AcProfiles | Out-Null
                }
                8 { $cfg.VerifyIntegrityOnStart = -not $cfg.VerifyIntegrityOnStart }
                9 { if (Confirm-AcAction 'Restaurar toda la configuracion general.') { Reset-AcConfig | Out-Null } }
            }
            Save-AcConfig | Out-Null
        }
        catch {
            Write-Host ("  Error: {0}" -f $_.Exception.Message) -ForegroundColor Red
            Save-AcConfig | Out-Null
            Wait-AcEnter
        }
    }
}

function Show-AcInfo {
    $vd = Get-AcVirtualDesktop
    Write-AcTitle 'INFORMACION DEL SISTEMA'
    Write-Host ("  Version      : {0} v{1}" -f $script:AcProduct, $script:AcVersion)
    Write-Host ("  PowerShell   : {0} ({1})" -f $PSVersionTable.PSVersion, $(if ([Environment]::Is64BitProcess) { 'x64' } else { 'x86' }))
    Write-Host ("  Administrador: {0}" -f (Test-AcIsAdmin))
    Write-Host ("  DPI          : {0}" -f [ACv3.Dpi]::Mode)
    Write-Host ("  Firma script : {0}" -f (Get-AcSignatureStatus))
    $int = Test-AcIntegrity
    Write-Host ("  Integridad   : {0} ({1} archivos)" -f $int.Status, $int.Checked)
    foreach ($f in $int.Failures) { Write-Host "     - $f" -ForegroundColor Red }
    Write-Host ("  Escritorio   : {0}" -f $vd.Summary)
    foreach ($m in (Get-AcMonitors)) { Write-Host ("     {0}" -f $m.ToString()) }
    Write-Host ("  Carpeta      : {0}" -f $script:AcPaths.Base)
    Write-Host '  Red          : esta aplicacion no realiza conexiones de red.'
}

function Test-AcIsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch { return $false }
}

function Start-AcCliMenu {
    while ($true) {
        Clear-AcScreen
        Show-AcHeader
        Write-Host '  [1] Iniciar automatizacion'
        Write-Host '  [2] Simulacion (mueve el cursor sin hacer clic)'
        Write-Host '  [3] Administrar puntos'
        Write-Host '  [4] Perfiles'
        Write-Host '  [5] Configurar ejecucion del perfil'
        Write-Host '  [6] Posicion actual del cursor'
        Write-Host '  [7] Estadisticas'
        Write-Host '  [8] Configuracion general'
        Write-Host '  [9] Informacion, monitores e integridad'
        Write-Host '  [0] Salir'
        $c = Read-AcChoice -Max 9
        try {
            switch ($c) {
                0 { Save-AcConfig | Out-Null; Write-AcLog -Level Info -Message 'Salida desde CLI.'; return }
                1 { $plan = New-AcEnginePlan -ProfileObject (Get-AcCurrentProfile); [void](Invoke-AcCliRun -Plan $plan); Wait-AcEnter }
                2 { $plan = New-AcEnginePlan -ProfileObject (Get-AcCurrentProfile) -DryRun; [void](Invoke-AcCliRun -Plan $plan); Wait-AcEnter }
                3 { Invoke-AcPointsMenu }
                4 { Invoke-AcProfilesMenu }
                5 { Invoke-AcExecutionMenu }
                6 { Invoke-AcPositionMonitor }
                7 { Invoke-AcStatsMenu }
                8 { Invoke-AcSettingsMenu }
                9 { Show-AcInfo; Wait-AcEnter }
            }
        }
        catch {
            Write-Host ("  Error: {0}" -f $_.Exception.Message) -ForegroundColor Red
            Write-AcLog -Level Error -Message $_.Exception.Message
            Wait-AcEnter
        }
    }
}

# ----------------------------------------------------------------------------
# COMANDOS NO INTERACTIVOS
# ----------------------------------------------------------------------------

function Show-AcCliHelp {
    @'
USO:  AutoClicker.ps1 [-Mode GUI|CLI] [-Command <comando>] [opciones]

Sin -Command: GUI (por defecto) o menu interactivo con -Mode CLI.

Comandos:
  run              Ejecuta un perfil   (-ProfileName, -Cycles, -Clicks, -Duration, -Interval, -Immediate, -Yes)
  simulate         Igual que run pero sin clics (solo mueve el cursor)
  list-profiles    Lista perfiles
  show-profile     Muestra un perfil en JSON (-ProfileName)
  list-points      Lista puntos del perfil (-ProfileName)
  add-point        Agrega punto (-ProfileName -Name -X -Y)
  capture-point    Captura un punto con clic (-ProfileName -Name)
  new-profile      Crea perfil (-ProfileName)
  export-profile   Exporta perfil (-ProfileName -OutFile)
  import-profile   Importa perfil (-InputFile)
  export-stats     Exporta estadisticas CSV (-OutFile)
  position         Muestra la posicion actual del cursor
  monitors         Lista monitores y escritorio virtual
  verify           Verifica integridad (integrity.sha256)
  info             Informacion del sistema
  help             Esta ayuda

Codigos de salida: 0 correcto, 1 error, 2 argumentos invalidos.
'@ | Write-Host
}

function Invoke-AcCliCommand {
    param(
        [Parameter(Mandatory)][string]$Command,
        [string]$ProfileName,
        [string]$Name,
        [Nullable[int]]$X,
        [Nullable[int]]$Y,
        [Nullable[long]]$Cycles,
        [Nullable[long]]$Clicks,
        [Nullable[double]]$Duration,
        [string]$Interval,
        [string]$OutFile,
        [string]$InputFile,
        [switch]$Immediate,
        [switch]$Yes
    )
    $getProfile = {
        if ($ProfileName) { return (Get-AcProfile $ProfileName) }
        return (Get-AcCurrentProfile)
    }
    switch ($Command.ToLowerInvariant()) {
        { $_ -in 'run', 'simulate' } {
            $p = & $getProfile
            $iv = $null
            if ($Interval) {
                $iv = ConvertTo-AcIntervalMs -Text $Interval -Unit 's'
                if ($null -eq $iv) { Write-Host "Intervalo invalido: $Interval" -ForegroundColor Red; return 2 }
            }
            $plan = New-AcEnginePlan -ProfileObject $p -Cycles $Cycles -Clicks $Clicks -DurationSec $Duration -IntervalMs $iv -Immediate:$Immediate -DryRun:($_ -eq 'simulate')
            if ((Test-AcPlanIsInfinite $plan) -and -not $Yes) {
                Write-Host 'Ejecucion sin limites: agregue -Yes para confirmar o use -Cycles/-Duration.' -ForegroundColor Yellow
                return 2
            }
            $rec = Invoke-AcCliRun -Plan $plan -AssumeYes:$Yes
            if ($null -eq $rec) { return 1 }
            if ((Get-AcEngine).State -eq [ACv3.EngineState]::Error) { return 1 }
            return 0
        }
        'list-profiles' { Get-AcProfileList | Format-Table Name, Points, Valid, Modified, File -AutoSize | Out-String | Write-Host; return 0 }
        'show-profile' { Write-Host (ConvertTo-AcProfileJson (& $getProfile)); return 0 }
        'list-points' {
            $p = & $getProfile
            $script:AcCurrentProfile = $p
            Show-AcPointList
            return 0
        }
        'new-profile' {
            if (-not $ProfileName) { Write-Host 'Falta -ProfileName.' -ForegroundColor Red; return 2 }
            New-AcProfile -Name $ProfileName | Out-Null
            Write-Host "Perfil creado: $ProfileName"
            return 0
        }
        'add-point' {
            if ($null -eq $X -or $null -eq $Y) { Write-Host 'Faltan -X y -Y.' -ForegroundColor Red; return 2 }
            $p = & $getProfile
            if (-not $Name) { $Name = Get-AcNextPointName $p.Points }
            Add-AcPoint $p (New-AcPoint -Name $Name -X ([int]$X) -Y ([int]$Y))
            Save-AcProfile $p | Out-Null
            Write-Host "Punto agregado a $($p.Name): $Name ($X,$Y)"
            return 0
        }
        'capture-point' {
            $p = & $getProfile
            Write-Host 'Haz clic izquierdo en la posicion deseada (ESC cancela)...'
            $pos = Wait-AcClickCapture
            if ($null -eq $pos) { Write-Host 'Cancelado.'; return 1 }
            if (-not $Name) { $Name = Get-AcNextPointName $p.Points }
            Add-AcPoint $p (New-AcPoint -Name $Name -X $pos.X -Y $pos.Y)
            Save-AcProfile $p | Out-Null
            Write-Host "Punto capturado: $Name ($($pos.X),$($pos.Y))"
            return 0
        }
        'export-profile' {
            $p = & $getProfile
            if (-not $OutFile) { Write-Host 'Falta -OutFile.' -ForegroundColor Red; return 2 }
            Export-AcProfile -Name $p.Name -Path $OutFile | Out-Null
            Write-Host "Exportado: $OutFile"
            return 0
        }
        'import-profile' {
            if (-not $InputFile) { Write-Host 'Falta -InputFile.' -ForegroundColor Red; return 2 }
            $r = Import-AcProfile -Path $InputFile
            Write-Host "Importado: $($r.Profile.Name) (puntos desactivados: $($r.DisabledPoints))"
            return 0
        }
        'export-stats' {
            if (-not $OutFile) { $OutFile = Join-Path $script:AcPaths.LogsDir ('estadisticas-{0}.csv' -f (Get-Date).ToString('yyyyMMdd-HHmm')) }
            Export-AcStatisticsCsv -Path $OutFile | Out-Null
            Write-Host "Exportado: $OutFile"
            return 0
        }
        'position' { $pos = Get-AcCursorPosition; Write-Host ("X={0} Y={1} ({2})" -f $pos.X, $pos.Y, (Get-AcMonitorLabel $pos.X $pos.Y)); return 0 }
        'monitors' {
            Write-Host (Get-AcVirtualDesktop).Summary
            foreach ($m in (Get-AcMonitors)) { Write-Host ("  " + $m.ToString()) }
            return 0
        }
        'verify' {
            $r = Test-AcIntegrity
            Write-Host ("Integridad: {0} ({1} archivos)" -f $r.Status, $r.Checked)
            foreach ($f in $r.Failures) { Write-Host "  $f" -ForegroundColor Red }
            if ($r.Status -eq 'Mismatch') { return 1 }
            return 0
        }
        'info' { Show-AcInfo; return 0 }
        'help' { Show-AcCliHelp; return 0 }
        default { Write-Host "Comando desconocido: $Command" -ForegroundColor Red; Show-AcCliHelp; return 2 }
    }
}
