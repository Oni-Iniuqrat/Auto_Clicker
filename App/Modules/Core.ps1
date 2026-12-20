# ============================================================================
# AutoClicker Secure Portable v3.0 - Modulo Core
# Archivo: App/Modules/Core.ps1
# Responsabilidades: rutas portables, carga del motor nativo, registro de
# eventos, configuracion general y verificacion de integridad (Capa 1).
# ============================================================================

Set-StrictMode -Version 2.0

$script:AcVersion  = '3.1.1'
$script:AcProduct  = 'AutoClicker Secure Portable'
$script:AcLogBuffer = New-Object System.Collections.Generic.List[string]
$script:AcPaths    = $null
$script:AcConfig   = $null

# ----------------------------------------------------------------------------
# RUTAS PORTABLES
# ----------------------------------------------------------------------------

function Resolve-AcPath {
    <# Convierte una ruta relativa a la carpeta de la aplicacion en absoluta. #>
    param([Parameter(Mandatory)][string]$Path)
    if ([System.IO.Path]::IsPathRooted($Path)) { return $Path }
    return [System.IO.Path]::GetFullPath((Join-Path $script:AcPaths.Base $Path))
}

function Initialize-AcPaths {
    param([Parameter(Mandatory)][string]$Base)
    $script:AcPaths = [pscustomobject]@{
        Base        = $Base
        Modules     = Join-Path $Base 'Modules'
        UI          = Join-Path $Base 'UI'
        ConfigFile  = Join-Path $Base 'config.json'
        ProfilesDir = Join-Path $Base 'Profiles'
        LogsDir     = Join-Path $Base 'Logs'
        Manifest    = Join-Path $Base 'integrity.sha256'
    }
    foreach ($dir in @($script:AcPaths.ProfilesDir, $script:AcPaths.LogsDir)) {
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
    }
    return $script:AcPaths
}

function Update-AcDataPaths {
    <# Aplica ProfilesDir/LogsDir de la configuracion (Capa 4: aislamiento). #>
    if ($null -eq $script:AcConfig) { return }
    $p = Resolve-AcPath $script:AcConfig.ProfilesDir
    $l = Resolve-AcPath $script:AcConfig.LogsDir
    foreach ($dir in @($p, $l)) {
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
    }
    $script:AcPaths.ProfilesDir = $p
    $script:AcPaths.LogsDir = $l
}

# ----------------------------------------------------------------------------
# MOTOR NATIVO
# ----------------------------------------------------------------------------

function Import-AcNativeEngine {
    <# Compila Engine.cs una sola vez por sesion y activa conciencia DPI. #>
    if (-not ('ACv3.ClickEngine' -as [type])) {
        $source = Join-Path $script:AcPaths.Modules 'Engine.cs'
        if (-not (Test-Path -LiteralPath $source)) {
            throw "No se encuentra el motor nativo: $source"
        }
        Add-Type -TypeDefinition (Get-Content -LiteralPath $source -Raw -Encoding UTF8) -Language CSharp -ErrorAction Stop
    }
    $mode = [ACv3.Dpi]::Initialize()
    Write-AcLog -Level Info -Message "Motor nativo cargado. DPI: $mode. Proceso: $(if ([Environment]::Is64BitProcess) {'x64'} else {'x86'})."
    return $mode
}

# ----------------------------------------------------------------------------
# REGISTRO (sin datos privados: no se registran titulos de ventanas ni
# contenido de aplicaciones, solo eventos del propio programa)
# ----------------------------------------------------------------------------

function Write-AcLog {
    param(
        [ValidateSet('Debug', 'Info', 'Warn', 'Error')][string]$Level = 'Info',
        [Parameter(Mandatory)][AllowEmptyString()][string]$Message,
        [string]$Timestamp
    )
    $levels = @{ Debug = 0; Info = 1; Warn = 2; Error = 3 }
    $min = 'Info'
    if ($null -ne $script:AcConfig -and $script:AcConfig.PSObject.Properties['LogLevel']) { $min = $script:AcConfig.LogLevel }
    if (-not $levels.ContainsKey($min)) { $min = 'Info' }
    if ($levels[$Level] -lt $levels[$min]) { return }

    if (-not $Timestamp) { $Timestamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff') }
    $clean = ($Message -replace '[\r\n]+', ' ')
    $line = '{0} [{1}] {2}' -f $Timestamp, $Level.ToUpper(), $clean

    $script:AcLogBuffer.Add($line)
    while ($script:AcLogBuffer.Count -gt 2000) { $script:AcLogBuffer.RemoveAt(0) }

    if ($null -ne $script:AcPaths) {
        try {
            $file = Join-Path $script:AcPaths.LogsDir ('autoclicker-{0}.log' -f (Get-Date).ToString('yyyyMMdd'))
            [System.IO.File]::AppendAllText($file, $line + [Environment]::NewLine, [System.Text.Encoding]::UTF8)
        }
        catch {
            # El registro nunca debe detener la aplicacion.
            Write-Verbose "No se pudo escribir el registro: $($_.Exception.Message)"
        }
    }
}

function Get-AcLogLines {
    param([int]$Last = 500)
    $count = $script:AcLogBuffer.Count
    if ($count -le $Last) { return $script:AcLogBuffer.ToArray() }
    return $script:AcLogBuffer.GetRange($count - $Last, $Last).ToArray()
}

# ----------------------------------------------------------------------------
# CONFIGURACION GENERAL
# ----------------------------------------------------------------------------

function Get-AcDefaultConfig {
    return [pscustomobject][ordered]@{
        SchemaVersion          = 3
        Theme                  = 'Dark'
        Hotkeys                = [pscustomobject][ordered]@{ Stop = 'F6'; Pause = 'F7'; Emergency = 'F8' }
        Defaults               = [pscustomobject][ordered]@{
            IntervalMs       = 2000
            InitialDelayMs   = 5000
            Button           = 'Left'
            DoubleClick      = $false
            DoubleClickGapMs = 80
        }
        SafetyMaxCycles        = 1000000
        ConfirmInfinite        = $true
        MinimizeToTray         = $false
        VerifyPosition         = $true
        ProfilesDir            = 'Profiles'
        LogsDir                = 'Logs'
        ActiveProfile          = 'Pruebas'
        AutoSave               = $true
        VerifyIntegrityOnStart = $true
        LogLevel               = 'Info'
    }
}

function Get-AcConfig {
    if ($null -eq $script:AcConfig) { Import-AcConfig | Out-Null }
    return $script:AcConfig
}

function Import-AcConfig {
    $defaults = Get-AcDefaultConfig
    $file = $script:AcPaths.ConfigFile
    if (-not (Test-Path -LiteralPath $file)) {
        $script:AcConfig = $defaults
        Save-AcConfig | Out-Null
        return $script:AcConfig
    }
    try {
        $raw = Get-Content -LiteralPath $file -Raw -Encoding UTF8
        $saved = $raw | ConvertFrom-Json -ErrorAction Stop
        $script:AcConfig = Merge-AcConfig -Defaults $defaults -Saved $saved
        $problems = Test-AcConfigObject $script:AcConfig
        if ($problems.Count -gt 0) {
            Write-AcLog -Level Warn -Message ("Configuracion corregida: " + ($problems -join '; '))
            $script:AcConfig = Repair-AcConfig $script:AcConfig
        }
    }
    catch {
        $backup = "$file.corrupto-$((Get-Date).ToString('yyyyMMddHHmmss'))"
        try { Copy-Item -LiteralPath $file -Destination $backup -Force } catch { Write-Verbose $_.Exception.Message }
        Write-AcLog -Level Error -Message "config.json invalido; se usan valores predeterminados. Copia: $backup"
        $script:AcConfig = $defaults
    }
    Save-AcConfig | Out-Null
    return $script:AcConfig
}

function Merge-AcConfig {
    param($Defaults, $Saved)
    $result = $Defaults
    foreach ($prop in $Defaults.PSObject.Properties) {
        $name = $prop.Name
        if ($null -eq $Saved -or -not $Saved.PSObject.Properties[$name]) { continue }
        $value = $Saved.$name
        if ($prop.Value -is [pscustomobject] -and $value -is [pscustomobject]) {
            foreach ($sub in $prop.Value.PSObject.Properties) {
                if ($value.PSObject.Properties[$sub.Name]) { $prop.Value.($sub.Name) = $value.($sub.Name) }
            }
        }
        elseif ($null -ne $value) {
            $result.$name = $value
        }
    }
    return $result
}

function Save-AcConfig {
    if ($null -eq $script:AcConfig) { return $false }
    try {
        $json = $script:AcConfig | ConvertTo-Json -Depth 6
        Write-AcTextFileAtomic -Path $script:AcPaths.ConfigFile -Content $json
        return $true
    }
    catch {
        Write-AcLog -Level Error -Message "No se pudo guardar config.json: $($_.Exception.Message)"
        return $false
    }
}

function Reset-AcConfig {
    $script:AcConfig = Get-AcDefaultConfig
    Save-AcConfig | Out-Null
    Update-AcDataPaths
    Write-AcLog -Level Info -Message 'Configuracion restaurada a valores predeterminados.'
    return $script:AcConfig
}

function Write-AcTextFileAtomic {
    <# Escribe a un temporal y reemplaza: evita JSON truncados si hay un corte. #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyString()][string]$Content)
    $tmp = "$Path.tmp"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tmp, $Content, $utf8NoBom)
    if (Test-Path -LiteralPath $Path) {
        [System.IO.File]::Copy($tmp, $Path, $true)
        [System.IO.File]::Delete($tmp)
    }
    else {
        [System.IO.File]::Move($tmp, $Path)
    }
}

# ----------------------------------------------------------------------------
# INTEGRIDAD (Capa 1)
# ----------------------------------------------------------------------------

function Test-AcIntegrity {
    <#
    Verifica integrity.sha256 (formato sha256sum: "<hash>  <ruta/relativa>").
    Devuelve objeto con Status: Ok | NoManifest | Mismatch y la lista de fallos.
    #>
    $manifest = $script:AcPaths.Manifest
    if (-not (Test-Path -LiteralPath $manifest)) {
        return [pscustomobject]@{ Status = 'NoManifest'; Failures = @(); Checked = 0 }
    }
    $failures = New-Object System.Collections.Generic.List[string]
    $checked = 0
    foreach ($line in (Get-Content -LiteralPath $manifest -Encoding UTF8)) {
        if ($line -match '^\s*#' -or [string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -notmatch '^([0-9a-fA-F]{64})\s+\*?(.+)$') { $failures.Add("Linea invalida: $line"); continue }
        $expected = $Matches[1].ToLowerInvariant()
        $rel = $Matches[2].Trim()
        $full = Join-Path $script:AcPaths.Base ($rel -replace '/', '\')
        $checked++
        if (-not (Test-Path -LiteralPath $full)) { $failures.Add("Falta: $rel"); continue }
        $actual = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $expected) { $failures.Add("Modificado: $rel") }
    }
    $status = if ($failures.Count -eq 0) { 'Ok' } else { 'Mismatch' }
    return [pscustomobject]@{ Status = $status; Failures = $failures.ToArray(); Checked = $checked }
}

function Get-AcSignatureStatus {
    <# Estado de firma Authenticode del script principal (informativo). #>
    try {
        $sig = Get-AuthenticodeSignature -LiteralPath (Join-Path $script:AcPaths.Base 'AutoClicker.ps1')
        return [string]$sig.Status
    }
    catch { return 'Desconocido' }
}

# ----------------------------------------------------------------------------
# INICIALIZACION GENERAL
# ----------------------------------------------------------------------------

function Initialize-AcEnvironment {
    param([Parameter(Mandatory)][string]$Base, [switch]$SkipIntegrity, [switch]$SkipNative)

    Initialize-AcPaths -Base $Base | Out-Null
    Import-AcConfig | Out-Null
    Update-AcDataPaths
    Write-AcLog -Level Info -Message "$script:AcProduct v$script:AcVersion iniciado. PowerShell $($PSVersionTable.PSVersion)."

    $integrity = [pscustomobject]@{ Status = 'Omitida'; Failures = @(); Checked = 0 }
    if (-not $SkipIntegrity -and $script:AcConfig.VerifyIntegrityOnStart) {
        $integrity = Test-AcIntegrity
        switch ($integrity.Status) {
            'Ok' { Write-AcLog -Level Info -Message "Integridad verificada ($($integrity.Checked) archivos)." }
            'NoManifest' { Write-AcLog -Level Info -Message 'Sin manifiesto de integridad (copia de desarrollo).' }
            default { Write-AcLog -Level Warn -Message ('Integridad comprometida: ' + ($integrity.Failures -join '; ')) }
        }
    }

    if (-not $SkipNative) { Import-AcNativeEngine | Out-Null }
    Initialize-AcProfiles | Out-Null
    return $integrity
}
