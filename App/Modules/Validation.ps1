# ============================================================================
# AutoClicker Secure Portable v3.0 - Modulo Validation
# Archivo: App/Modules/Validation.ps1
# Responsabilidades: interpretacion de numeros (punto o coma decimal),
# intervalos, nombres, coordenadas y validacion de perfiles/configuracion.
# ============================================================================

Set-StrictMode -Version 2.0

$script:AcButtons     = @('Left', 'Right', 'Middle')
$script:AcThemes      = @('Dark', 'Light')
$script:AcTimingModes = @('AfterClick', 'FixedRate')
$script:AcStartModes  = @('Immediate', 'Delayed')

# Intervalos predefinidos (etiqueta -> ms)
$script:AcIntervalPresets = [ordered]@{
    '0.1 s'  = 100
    '0.25 s' = 250
    '0.5 s'  = 500
    '1 s'    = 1000
    '2 s'    = 2000
    '3 s'    = 3000
    '5 s'    = 5000
    '10 s'   = 10000
    '30 s'   = 30000
}

$script:AcButtonNames = @{ Left = 'Izquierdo'; Right = 'Derecho'; Middle = 'Central' }

function ConvertTo-AcNumber {
    <#
    Interpreta "0.25", "0,25", " 2 " de forma independiente de la cultura.
    Rechaza separadores de miles ambiguos ("1.000,5"), NaN e infinitos.
    Devuelve $null si no es valido.
    #>
    param([AllowNull()][AllowEmptyString()][string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $t = $Text.Trim()
    if (@($t.ToCharArray() | Where-Object { $_ -eq '.' -or $_ -eq ',' }).Count -gt 1) { return $null }
    $t = $t.Replace(',', '.')
    if ($t -notmatch '^[+-]?(\d+(\.\d*)?|\.\d+)$') { return $null }
    $n = 0.0
    $ok = [double]::TryParse($t, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)
    if (-not $ok -or [double]::IsNaN($n) -or [double]::IsInfinity($n)) { return $null }
    return $n
}

function ConvertTo-AcIntervalMs {
    <#
    Convierte texto a milisegundos. Unit: 's' o 'ms'.
    Acepta sufijos "ms" o "s" en el propio texto ("250ms", "0,5 s").
    Devuelve $null si es invalido o fuera de [MinMs, MaxMs].
    #>
    param(
        [AllowEmptyString()][string]$Text,
        [ValidateSet('s', 'ms')][string]$Unit = 's',
        [int]$MinMs = 10,
        [int]$MaxMs = 86400000
    )
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $t = $Text.Trim().ToLowerInvariant()
    if ($t.EndsWith('ms')) { $Unit = 'ms'; $t = $t.Substring(0, $t.Length - 2).Trim() }
    elseif ($t.EndsWith('s')) { $Unit = 's'; $t = $t.Substring(0, $t.Length - 1).Trim() }
    $n = ConvertTo-AcNumber $t
    if ($null -eq $n) { return $null }
    $ms = if ($Unit -eq 's') { $n * 1000.0 } else { $n }
    $ms = [int][math]::Round($ms, [MidpointRounding]::AwayFromZero)
    if ($ms -lt $MinMs -or $ms -gt $MaxMs) { return $null }
    return $ms
}

function Format-AcInterval {
    param([int]$Ms)
    if ($Ms -lt 1000) { return "$Ms ms" }
    $s = $Ms / 1000.0
    return ($s.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture) + ' s')
}

function Get-AcIntervalPresetName {
    param([int]$Ms)
    foreach ($k in $script:AcIntervalPresets.Keys) {
        if ($script:AcIntervalPresets[$k] -eq $Ms) { return $k }
    }
    return 'Personalizado'
}

function Test-AcName {
    <# Nombre apto para perfil/punto: 1-60 caracteres, sin caracteres de ruta. #>
    param([AllowEmptyString()][string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    if ($Name.Length -gt 60) { return $false }
    $invalid = [System.IO.Path]::GetInvalidFileNameChars() + [char[]]'\/:*?"<>|'
    foreach ($c in $Name.ToCharArray()) { if ($invalid -contains $c) { return $false } }
    if ($Name.Trim() -in @('.', '..')) { return $false }
    return $true
}

function Test-AcIntRange {
    param($Value, [long]$Min, [long]$Max)
    if ($null -eq $Value) { return $false }
    $n = 0L
    if (-not [long]::TryParse([string]$Value, [ref]$n)) { return $false }
    return ($n -ge $Min -and $n -le $Max)
}

function Test-AcCoordinate {
    <# Valida contra los monitores reales; si el motor nativo no esta cargado, solo rango numerico. #>
    param([int]$X, [int]$Y)
    if ($env:OS -eq 'Windows_NT' -and ('ACv3.VirtualDesktop' -as [type])) {
        try { return [ACv3.VirtualDesktop]::IsOnAnyMonitor($X, $Y) } catch { return $false }
    }
    return ($X -ge -100000 -and $X -le 100000 -and $Y -ge -100000 -and $Y -le 100000)
}

function Get-AcPropValue {
    <# Lectura segura de propiedades con StrictMode. #>
    param($Object, [string]$Name, $Default = $null)
    if ($null -eq $Object) { return $Default }
    if ($Object -is [hashtable]) { if ($Object.ContainsKey($Name)) { return $Object[$Name] } else { return $Default } }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $Default }
    return $p.Value
}

function Test-AcProfileObject {
    <#
    Valida un perfil (objeto ConvertFrom-Json). Devuelve lista de errores.
    CheckScreen: valida tambien que los puntos esten en un monitor.
    #>
    param($ProfileObject, [switch]$CheckScreen)
    $errors = New-Object System.Collections.Generic.List[string]
    if ($null -eq $ProfileObject) { $errors.Add('Perfil vacio.'); return , $errors.ToArray() }

    $name = Get-AcPropValue $ProfileObject 'Name'
    if (-not (Test-AcName ([string]$name))) { $errors.Add("Nombre de perfil invalido: '$name'.") }
    $sv = Get-AcPropValue $ProfileObject 'SchemaVersion' 3
    if (-not (Test-AcIntRange $sv 1 3)) { $errors.Add("SchemaVersion no soportado: $sv.") }
    if (-not (Test-AcIntRange (Get-AcPropValue $ProfileObject 'IntervalMs') 10 86400000)) { $errors.Add('IntervalMs fuera de rango (10 - 86400000).') }
    if (-not (Test-AcIntRange (Get-AcPropValue $ProfileObject 'InitialDelayMs' 0) 0 3600000)) { $errors.Add('InitialDelayMs fuera de rango (0 - 3600000).') }
    if ((Get-AcPropValue $ProfileObject 'Button' 'Left') -notin $script:AcButtons) { $errors.Add('Button debe ser Left, Right o Middle.') }
    if (-not (Test-AcIntRange (Get-AcPropValue $ProfileObject 'DoubleClickGapMs' 80) 0 2000)) { $errors.Add('DoubleClickGapMs fuera de rango (0 - 2000).') }
    foreach ($k in 'MaxCycles', 'MaxClicks', 'MaxDurationSec', 'CyclePauseMs') {
        if (-not (Test-AcIntRange (Get-AcPropValue $ProfileObject $k 0) 0 1000000000)) { $errors.Add("$k fuera de rango.") }
    }
    if ((Get-AcPropValue $ProfileObject 'TimingMode' 'AfterClick') -notin $script:AcTimingModes) { $errors.Add('TimingMode invalido.') }
    if ((Get-AcPropValue $ProfileObject 'StartMode' 'Delayed') -notin $script:AcStartModes) { $errors.Add('StartMode invalido.') }
    $dc = Get-AcPropValue $ProfileObject 'DoubleClick' $false
    if ($dc -isnot [bool]) { $errors.Add('DoubleClick debe ser booleano.') }

    $points = @(Get-AcPropValue $ProfileObject 'Points' @())
    if ($points.Count -gt 500) { $errors.Add('Demasiados puntos (maximo 500).') }
    $ids = @{}
    $i = 0
    foreach ($pt in $points) {
        $i++
        if ($null -eq $pt) { $errors.Add("Punto #$i vacio."); continue }
        $pn = [string](Get-AcPropValue $pt 'Name' '')
        if (-not (Test-AcName $pn)) { $errors.Add("Punto #${i}: nombre invalido.") }
        $x = Get-AcPropValue $pt 'X'; $y = Get-AcPropValue $pt 'Y'
        if (-not (Test-AcIntRange $x -100000 100000) -or -not (Test-AcIntRange $y -100000 100000)) {
            $errors.Add("Punto #${i}: coordenadas invalidas.")
        }
        elseif ($CheckScreen -and -not (Test-AcCoordinate ([int]$x) ([int]$y))) {
            $errors.Add("Punto #$i '$pn' ($x,$y) fuera de los monitores actuales.")
        }
        if (-not (Test-AcIntRange (Get-AcPropValue $pt 'DelayMs' -1) -1 86400000)) { $errors.Add("Punto #${i}: DelayMs invalido.") }
        $act = [string](Get-AcPropValue $pt 'Action' 'Click')
        if ($act -notin @('Click', 'Swipe')) { $errors.Add("Punto #${i}: Action debe ser Click o Swipe.") }
        elseif ($act -eq 'Swipe') {
            $ex = Get-AcPropValue $pt 'EndX'; $ey = Get-AcPropValue $pt 'EndY'
            if (-not (Test-AcIntRange $ex -100000 100000) -or -not (Test-AcIntRange $ey -100000 100000)) { $errors.Add("Punto #${i}: EndX/EndY invalidos.") }
            elseif ($CheckScreen -and -not (Test-AcCoordinate ([int]$ex) ([int]$ey))) { $errors.Add("Punto #$i '$pn': fin del arrastre ($ex,$ey) fuera de los monitores.") }
            if (-not (Test-AcIntRange (Get-AcPropValue $pt 'SwipeMs' 300) 50 5000)) { $errors.Add("Punto #${i}: SwipeMs fuera de rango (50 - 5000).") }
        }
        $en = Get-AcPropValue $pt 'Enabled' $true
        if ($en -isnot [bool]) { $errors.Add("Punto #${i}: Enabled debe ser booleano.") }
        $id = [string](Get-AcPropValue $pt 'Id' '')
        if ($id) {
            if ($ids.ContainsKey($id)) { $errors.Add("Punto #${i}: Id duplicado.") } else { $ids[$id] = $true }
        }
    }
    return , $errors.ToArray()
}

function Test-AcConfigObject {
    param($Config)
    $errors = New-Object System.Collections.Generic.List[string]
    if ((Get-AcPropValue $Config 'Theme') -notin $script:AcThemes) { $errors.Add('Theme') }
    $d = Get-AcPropValue $Config 'Defaults'
    if ($null -eq $d) { $errors.Add('Defaults') }
    else {
        if (-not (Test-AcIntRange (Get-AcPropValue $d 'IntervalMs') 10 86400000)) { $errors.Add('Defaults.IntervalMs') }
        if (-not (Test-AcIntRange (Get-AcPropValue $d 'InitialDelayMs') 0 3600000)) { $errors.Add('Defaults.InitialDelayMs') }
        if ((Get-AcPropValue $d 'Button') -notin $script:AcButtons) { $errors.Add('Defaults.Button') }
        if ((Get-AcPropValue $d 'DoubleClick') -isnot [bool]) { $errors.Add('Defaults.DoubleClick') }
        if (-not (Test-AcIntRange (Get-AcPropValue $d 'DoubleClickGapMs') 0 2000)) { $errors.Add('Defaults.DoubleClickGapMs') }
    }
    $h = Get-AcPropValue $Config 'Hotkeys'
    if ($null -eq $h) { $errors.Add('Hotkeys') }
    else {
        foreach ($k in 'Stop', 'Pause', 'Emergency') {
            if ($null -eq (ConvertTo-AcVirtualKey ([string](Get-AcPropValue $h $k)))) { $errors.Add("Hotkeys.$k") }
        }
    }
    if (-not (Test-AcIntRange (Get-AcPropValue $Config 'SafetyMaxCycles') 1 1000000000)) { $errors.Add('SafetyMaxCycles') }
    foreach ($b in 'ConfirmInfinite', 'VerifyPosition', 'AutoSave', 'VerifyIntegrityOnStart', 'MinimizeToTray') {
        if ((Get-AcPropValue $Config $b) -isnot [bool]) { $errors.Add($b) }
    }
    foreach ($dir in 'ProfilesDir', 'LogsDir') {
        $v = [string](Get-AcPropValue $Config $dir '')
        if ([string]::IsNullOrWhiteSpace($v) -or $v.IndexOfAny([System.IO.Path]::GetInvalidPathChars()) -ge 0) { $errors.Add($dir) }
    }
    if ((Get-AcPropValue $Config 'LogLevel') -notin @('Debug', 'Info', 'Warn', 'Error')) { $errors.Add('LogLevel') }
    return , $errors.ToArray()
}

function Repair-AcConfig {
    <# Sustituye solo los valores invalidos por los predeterminados. #>
    param($Config)
    $def = Get-AcDefaultConfig
    $bad = Test-AcConfigObject $Config
    foreach ($item in $bad) {
        $parts = $item.Split('.')
        if ($parts.Count -eq 2) { $Config.($parts[0]).($parts[1]) = $def.($parts[0]).($parts[1]) }
        else { $Config.($parts[0]) = $def.($parts[0]) }
    }
    return $Config
}

# Teclas de funcion y comunes -> codigos virtuales Win32
$script:AcVirtualKeys = [ordered]@{
    'F1' = 0x70; 'F2' = 0x71; 'F3' = 0x72; 'F4' = 0x73; 'F5' = 0x74; 'F6' = 0x75
    'F7' = 0x76; 'F8' = 0x77; 'F9' = 0x78; 'F10' = 0x79; 'F11' = 0x7A; 'F12' = 0x7B
    'Pause' = 0x13; 'ScrollLock' = 0x91; 'Insert' = 0x2D; 'Home' = 0x24; 'End' = 0x23
    'PageUp' = 0x21; 'PageDown' = 0x22; 'Escape' = 0x1B
}

function ConvertTo-AcVirtualKey {
    param([AllowEmptyString()][string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $null }
    foreach ($k in $script:AcVirtualKeys.Keys) {
        if ($k -ieq $Name.Trim()) { return [int]$script:AcVirtualKeys[$k] }
    }
    return $null
}
