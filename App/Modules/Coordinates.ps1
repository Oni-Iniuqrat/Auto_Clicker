# ============================================================================
# AutoClicker Secure Portable v3.0 - Modulo Coordinates
# Archivo: App/Modules/Coordinates.ps1
# Administrador de puntos y escritorio virtual multimonitor.
# Los puntos se almacenan en memoria como [ACv3.ClickPoint].
# ============================================================================

Set-StrictMode -Version 2.0

# ----------------------------------------------------------------------------
# ESCRITORIO VIRTUAL
# ----------------------------------------------------------------------------

function Get-AcVirtualDesktop {
    return [pscustomobject]@{
        Left    = [ACv3.VirtualDesktop]::Left
        Top     = [ACv3.VirtualDesktop]::Top
        Right   = [ACv3.VirtualDesktop]::Right
        Bottom  = [ACv3.VirtualDesktop]::Bottom
        Width   = [ACv3.VirtualDesktop]::Width
        Height  = [ACv3.VirtualDesktop]::Height
        Summary = [ACv3.VirtualDesktop]::Describe()
    }
}

function Get-AcMonitors {
    return @([ACv3.VirtualDesktop]::GetMonitors())
}

function Get-AcMonitorLabel {
    param([int]$X, [int]$Y)
    $m = [ACv3.VirtualDesktop]::MonitorAt($X, $Y)
    if ($null -eq $m) { return 'fuera de monitores' }
    $label = "Monitor $($m.Index)"
    if ($m.Primary) { $label += ' (principal)' }
    return "$label @$($m.ScalePercent)%"
}

function Get-AcMapLayout {
    <#
    Calcula la representacion escalada del escritorio virtual para dibujarla
    en un lienzo de Width x Height. Devuelve escala, desplazamiento y
    rectangulos de monitores ya transformados.
    #>
    param([double]$Width, [double]$Height, [double]$Margin = 10)
    $vd = Get-AcVirtualDesktop
    if ($vd.Width -le 0 -or $vd.Height -le 0 -or $Width -le 2 * $Margin -or $Height -le 2 * $Margin) { return $null }
    $scale = [math]::Min(($Width - 2 * $Margin) / $vd.Width, ($Height - 2 * $Margin) / $vd.Height)
    $offX = $Margin + (($Width - 2 * $Margin) - $vd.Width * $scale) / 2
    $offY = $Margin + (($Height - 2 * $Margin) - $vd.Height * $scale) / 2
    $mons = foreach ($m in (Get-AcMonitors)) {
        [pscustomobject]@{
            Monitor = $m
            X       = $offX + ($m.Left - $vd.Left) * $scale
            Y       = $offY + ($m.Top - $vd.Top) * $scale
            W       = $m.Width * $scale
            H       = $m.Height * $scale
        }
    }
    return [pscustomobject]@{
        Scale    = $scale
        OffsetX  = $offX
        OffsetY  = $offY
        Desktop  = $vd
        Monitors = @($mons)
    }
}

function ConvertTo-AcMapPoint {
    param($Layout, [int]$X, [int]$Y)
    return [pscustomobject]@{
        X = $Layout.OffsetX + ($X - $Layout.Desktop.Left) * $Layout.Scale
        Y = $Layout.OffsetY + ($Y - $Layout.Desktop.Top) * $Layout.Scale
    }
}

# ----------------------------------------------------------------------------
# PUNTOS
# ----------------------------------------------------------------------------

function New-AcPoint {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][int]$X,
        [Parameter(Mandatory)][int]$Y,
        [bool]$Enabled = $true,
        [int]$Order = 0,
        [int]$DelayMs = -1,
        [string]$Id,
        [ValidateSet('Click', 'Swipe')][string]$Action = 'Click',
        [int]$EndX = 0,
        [int]$EndY = 0,
        [int]$SwipeMs = 300
    )
    if (-not (Test-AcName $Name)) { throw "Nombre de punto invalido: '$Name'." }
    if ($DelayMs -lt -1 -or $DelayMs -gt 86400000) { throw 'Retardo del punto fuera de rango.' }
    $p = New-Object ACv3.ClickPoint
    if ($Id) { $p.Id = $Id }
    $p.Name = $Name.Trim()
    $p.X = $X
    $p.Y = $Y
    $p.Enabled = $Enabled
    $p.Order = $Order
    $p.DelayMs = $DelayMs
    Set-AcPointAction $p $Action $EndX $EndY $SwipeMs
    return $p
}

function Set-AcPointAction {
    <# Clic (por defecto) o arrastre: pulsa en X,Y, se mueve hasta EndX,EndY durante SwipeMs y suelta. #>
    param([Parameter(Mandatory)]$Point, [string]$Action = 'Click', [int]$EndX = 0, [int]$EndY = 0, [int]$SwipeMs = 300)
    if ($Action -eq 'Swipe') {
        if ($SwipeMs -lt 50 -or $SwipeMs -gt 5000) { throw 'Duracion del arrastre fuera de rango (50 - 5000 ms).' }
        if (-not (Test-AcCoordinate $EndX $EndY)) { throw "El fin del arrastre ($EndX, $EndY) esta fuera de los monitores." }
        $Point.Action = 'Swipe'; $Point.EndX = $EndX; $Point.EndY = $EndY; $Point.SwipeMs = $SwipeMs
    }
    else { $Point.Action = 'Click' }
}

function Get-AcNextPointName {
    param($Points)
    $n = @($Points).Count + 1
    $names = @($Points | ForEach-Object { $_.Name })
    while ($names -contains "Punto $n") { $n++ }
    return "Punto $n"
}

function Update-AcPointOrder {
    <# Renumera Order 1..N segun la posicion actual en la lista. #>
    param([Parameter(Mandatory)]$Points)
    $i = 1
    foreach ($p in $Points) { $p.Order = $i; $i++ }
}

function Add-AcPoint {
    param([Parameter(Mandatory)]$ProfileObject, [Parameter(Mandatory)]$Point)
    if ($ProfileObject.Points.Count -ge 500) { throw 'Maximo de 500 puntos por perfil.' }
    if (-not (Test-AcCoordinate $Point.X $Point.Y)) { throw "La posicion ($($Point.X), $($Point.Y)) esta fuera de los monitores." }
    $ProfileObject.Points.Add($Point)
    Update-AcPointOrder $ProfileObject.Points
    Write-AcLog -Level Info -Message "Punto agregado: $($Point.Name) ($($Point.X),$($Point.Y)) al perfil $($ProfileObject.Name)."
}

function Find-AcPointIndex {
    param([Parameter(Mandatory)]$ProfileObject, [Parameter(Mandatory)][string]$Id)
    for ($i = 0; $i -lt $ProfileObject.Points.Count; $i++) {
        if ($ProfileObject.Points[$i].Id -eq $Id) { return $i }
    }
    return -1
}

function Set-AcPoint {
    <# Edita un punto existente (nombre, coordenadas, estado, retardo). #>
    param(
        [Parameter(Mandatory)]$ProfileObject,
        [Parameter(Mandatory)][string]$Id,
        [string]$Name,
        [Nullable[int]]$X,
        [Nullable[int]]$Y,
        [Nullable[bool]]$Enabled,
        [Nullable[int]]$DelayMs,
        [string]$Action,
        [Nullable[int]]$EndX,
        [Nullable[int]]$EndY,
        [Nullable[int]]$SwipeMs
    )
    $idx = Find-AcPointIndex $ProfileObject $Id
    if ($idx -lt 0) { throw 'Punto no encontrado.' }
    $p = $ProfileObject.Points[$idx]
    $nx = if ($null -ne $X) { [int]$X } else { $p.X }
    $ny = if ($null -ne $Y) { [int]$Y } else { $p.Y }
    if (-not (Test-AcCoordinate $nx $ny)) { throw "La posicion ($nx, $ny) esta fuera de los monitores." }
    if ($PSBoundParameters.ContainsKey('Name') -and $Name) {
        if (-not (Test-AcName $Name)) { throw "Nombre invalido: '$Name'." }
        $p.Name = $Name.Trim()
    }
    $p.X = $nx
    $p.Y = $ny
    if ($null -ne $Enabled) { $p.Enabled = [bool]$Enabled }
    if ($null -ne $DelayMs) {
        if ($DelayMs -lt -1 -or $DelayMs -gt 86400000) { throw 'Retardo fuera de rango.' }
        $p.DelayMs = [int]$DelayMs
    }
    if ($Action) {
        $ex = if ($null -ne $EndX) { [int]$EndX } else { $p.EndX }
        $ey = if ($null -ne $EndY) { [int]$EndY } else { $p.EndY }
        $ms = if ($null -ne $SwipeMs) { [int]$SwipeMs } else { $p.SwipeMs }
        Set-AcPointAction $p $Action $ex $ey $ms
    }
    return $p
}

function Remove-AcPoint {
    param([Parameter(Mandatory)]$ProfileObject, [Parameter(Mandatory)][string]$Id)
    $idx = Find-AcPointIndex $ProfileObject $Id
    if ($idx -lt 0) { return $false }
    $name = $ProfileObject.Points[$idx].Name
    $ProfileObject.Points.RemoveAt($idx)
    Update-AcPointOrder $ProfileObject.Points
    Write-AcLog -Level Info -Message "Punto eliminado: $name."
    return $true
}

function Copy-AcPoint {
    <# Duplica un punto justo debajo del original. #>
    param([Parameter(Mandatory)]$ProfileObject, [Parameter(Mandatory)][string]$Id)
    $idx = Find-AcPointIndex $ProfileObject $Id
    if ($idx -lt 0) { throw 'Punto no encontrado.' }
    $src = $ProfileObject.Points[$idx]
    $copy = $src.Clone()
    $copy.Id = [guid]::NewGuid().ToString()
    $baseName = $src.Name
    if ($baseName.Length -gt 52) { $baseName = $baseName.Substring(0, 52) }
    $copy.Name = "$baseName (copia)"
    $ProfileObject.Points.Insert($idx + 1, $copy)
    Update-AcPointOrder $ProfileObject.Points
    return $copy
}

function Move-AcPoint {
    <# Direction: -1 sube, +1 baja. #>
    param([Parameter(Mandatory)]$ProfileObject, [Parameter(Mandatory)][string]$Id, [ValidateSet(-1, 1)][int]$Direction)
    $idx = Find-AcPointIndex $ProfileObject $Id
    $new = $idx + $Direction
    if ($idx -lt 0 -or $new -lt 0 -or $new -ge $ProfileObject.Points.Count) { return $false }
    $p = $ProfileObject.Points[$idx]
    $ProfileObject.Points.RemoveAt($idx)
    $ProfileObject.Points.Insert($new, $p)
    Update-AcPointOrder $ProfileObject.Points
    return $true
}

function Find-AcNearestPoint {
    param([Parameter(Mandatory)]$ProfileObject, [int]$X, [int]$Y)
    $best = $null; $bestD = [double]::MaxValue
    foreach ($p in $ProfileObject.Points) {
        $d = [math]::Pow($p.X - $X, 2) + [math]::Pow($p.Y - $Y, 2)
        if ($d -lt $bestD) { $bestD = $d; $best = $p }
    }
    return $best
}

function Remove-AcPoints {
    <# Elimina varios puntos por Id. Devuelve cuantos se eliminaron. #>
    param([Parameter(Mandatory)]$ProfileObject, [string[]]$Ids)
    $n = 0
    foreach ($id in @($Ids)) { if (Remove-AcPoint $ProfileObject $id) { $n++ } }
    return $n
}

function ConvertFrom-AcMacroEvents {
    <#
    Convierte acciones grabadas (X1,Y1,T1,X2,Y2,T2; T en ms) en puntos. Mas de 10 px entre pulsar y soltar es un
    arrastre (conserva su duracion, 50 - 5000 ms); si no, un clic. El tiempo hasta la accion siguiente se guarda
    como retardo propio del punto (el motor espera ese tiempo despues de la accion). El ultimo usa el intervalo del perfil.
    #>
    param([object[]]$Events)
    $out = New-Object System.Collections.Generic.List[object]
    $ev = @($Events)
    for ($i = 0; $i -lt $ev.Count; $i++) {
        $e = $ev[$i]
        $delay = -1
        if ($i + 1 -lt $ev.Count) { $delay = [int][Math]::Min(86400000, [Math]::Max(0, [Math]::Round($ev[$i + 1].T1 - $e.T2))) }
        $name = 'Macro {0}' -f ($i + 1)
        if ([Math]::Abs($e.X2 - $e.X1) -gt 10 -or [Math]::Abs($e.Y2 - $e.Y1) -gt 10) {
            $ms = [int][Math]::Min(5000, [Math]::Max(50, [Math]::Round($e.T2 - $e.T1)))
            $out.Add((New-AcPoint -Name $name -X $e.X1 -Y $e.Y1 -DelayMs $delay -Action Swipe -EndX $e.X2 -EndY $e.Y2 -SwipeMs $ms))
        }
        else { $out.Add((New-AcPoint -Name $name -X $e.X1 -Y $e.Y1 -DelayMs $delay)) }
    }
    return , $out.ToArray()
}

function New-AcMacroRecorder {
    <# Estado de grabacion de macro: clic izquierdo, arrastre y F9 (posicion sin clic). ESC termina. #>
    param([int]$TimeoutSec = 600)
    return @{ Events = (New-Object System.Collections.Generic.List[object]); Clock = [Diagnostics.Stopwatch]::StartNew()
        Armed = $false; Down = $null; F9 = $false; Done = $false; TimeoutMs = $TimeoutSec * 1000 }
}

function Step-AcMacroRecorder {
    <# Avanza la grabacion (llamar cada 10 - 20 ms). Devuelve $true al terminar (ESC o tiempo maximo). #>
    param([Parameter(Mandatory)][hashtable]$Rec)
    $now = $Rec.Clock.Elapsed.TotalMilliseconds
    $left = [ACv3.Keyboard]::IsDown(0x01); $f9 = [ACv3.Keyboard]::IsDown(0x78); $esc = [ACv3.Keyboard]::IsDown(0x1B)
    if (-not $Rec.Armed) { $Rec.Armed = (-not ($left -or $f9 -or $esc)) -and $now -gt 300; return $false }
    if ($esc -or $now -gt $Rec.TimeoutMs) { $Rec.Done = $true; return $true }
    if ($null -eq $Rec.Down -and $left) { $Rec.Down = @{ P = (Get-AcCursorPosition); T = $now } }
    elseif ($null -ne $Rec.Down -and -not $left) {
        $p = Get-AcCursorPosition
        $Rec.Events.Add([pscustomobject]@{ X1 = $Rec.Down.P.X; Y1 = $Rec.Down.P.Y; T1 = $Rec.Down.T; X2 = $p.X; Y2 = $p.Y; T2 = $now })
        $Rec.Down = $null
    }
    if ($f9 -and -not $Rec.F9 -and $null -eq $Rec.Down) {
        $p = Get-AcCursorPosition
        $Rec.Events.Add([pscustomobject]@{ X1 = $p.X; Y1 = $p.Y; T1 = $now; X2 = $p.X; Y2 = $p.Y; T2 = $now })
    }
    $Rec.F9 = $f9
    return $false
}

function Wait-AcMacroCapture {
    <# Grabacion bloqueante de macro (modo CLI). Devuelve los puntos (sin guardar). #>
    param([int]$TimeoutSec = 600)
    $rec = New-AcMacroRecorder -TimeoutSec $TimeoutSec
    while (-not (Step-AcMacroRecorder $rec)) { Start-Sleep -Milliseconds 10 }
    return , (ConvertFrom-AcMacroEvents -Events $rec.Events.ToArray())
}

function Wait-AcClickCapture {
    <#
    Captura bloqueante (modo CLI): espera un clic izquierdo (o F9) y devuelve
    la posicion. ESC cancela. No asume que el monitor principal empieza en 0,0.
    #>
    param([int]$TimeoutSec = 120)
    Wait-AcMouseRelease
    while ([ACv3.Keyboard]::IsDown(0x1B)) { Start-Sleep -Milliseconds 20 }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec) {
        if ([ACv3.Keyboard]::IsDown(0x1B)) { return $null }
        # Clic izquierdo o F9 (F9 captura sin enviar clic a la aplicacion de abajo)
        if ([ACv3.Keyboard]::IsDown(0x01) -or [ACv3.Keyboard]::IsDown(0x78)) {
            $pos = Get-AcCursorPosition
            Wait-AcMouseRelease
            if (Test-AcCoordinate $pos.X $pos.Y) { return $pos }
            return $null
        }
        Start-Sleep -Milliseconds 15
    }
    return $null
}
