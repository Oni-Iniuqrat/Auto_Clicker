# ============================================================================
# AutoClicker Secure Portable v3.0 - Modulo Profiles
# Archivo: App/Modules/Profiles.ps1
# Perfiles JSON (esquema compartido con Linux/macOS: shared/profile.schema.json)
# ============================================================================

Set-StrictMode -Version 2.0

$script:AcCurrentProfile = $null

function Get-AcProfileFileName {
    param([Parameter(Mandatory)][string]$Name)
    # Nombre de archivo seguro y estable (minusculas, sin acentos ni espacios raros)
    $norm = $Name.Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $norm.ToCharArray()) {
        $cat = [Globalization.CharUnicodeInfo]::GetUnicodeCategory($c)
        if ($cat -eq [Globalization.UnicodeCategory]::NonSpacingMark) { continue }
        if ([char]::IsLetterOrDigit($c) -or $c -eq '-' -or $c -eq '_') { [void]$sb.Append([char]::ToLowerInvariant($c)) }
        elseif ($c -eq ' ' -or $c -eq '.') { [void]$sb.Append('-') }
    }
    $slug = $sb.ToString().Trim('-')
    if (-not $slug) { $slug = 'perfil' }
    return "$slug.json"
}

function Get-AcProfilePath {
    param([Parameter(Mandatory)][string]$Name)
    return Join-Path $script:AcPaths.ProfilesDir (Get-AcProfileFileName $Name)
}

function New-AcProfileObject {
    <# Crea un perfil en memoria con los valores predeterminados de la configuracion. #>
    param([Parameter(Mandatory)][string]$Name, [string]$Description = '')
    if (-not (Test-AcName $Name)) { throw "Nombre de perfil invalido: '$Name'." }
    $d = (Get-AcConfig).Defaults
    $now = (Get-Date).ToUniversalTime().ToString('o')
    return [pscustomobject][ordered]@{
        SchemaVersion    = 3
        Id               = [guid]::NewGuid().ToString()
        Name             = $Name.Trim()
        Description      = $Description
        IntervalMs       = [int]$d.IntervalMs
        InitialDelayMs   = [int]$d.InitialDelayMs
        StartMode        = 'Delayed'
        Button           = [string]$d.Button
        DoubleClick      = [bool]$d.DoubleClick
        DoubleClickGapMs = [int]$d.DoubleClickGapMs
        MaxCycles        = 0
        MaxClicks        = 0
        MaxDurationSec   = 0
        CyclePauseMs     = 0
        TimingMode       = 'AfterClick'
        Points           = (New-Object 'System.Collections.Generic.List[ACv3.ClickPoint]')
        CreatedUtc       = $now
        ModifiedUtc      = $now
    }
}

function ConvertFrom-AcProfileJson {
    <# JSON -> perfil en memoria. Lanza excepcion con la lista de errores si no es valido. #>
    param([Parameter(Mandatory)][string]$Json, [switch]$CheckScreen)
    $obj = $Json | ConvertFrom-Json -ErrorAction Stop
    $errors = Test-AcProfileObject -ProfileObject $obj -CheckScreen:$CheckScreen
    if ($errors.Count -gt 0) { throw ('Perfil invalido: ' + ($errors -join ' ')) }

    $p = New-AcProfileObject -Name ([string]$obj.Name) -Description ([string](Get-AcPropValue $obj 'Description' ''))
    $p.Id = [string](Get-AcPropValue $obj 'Id' $p.Id)
    if (-not $p.Id) { $p.Id = [guid]::NewGuid().ToString() }
    $p.IntervalMs = [int]$obj.IntervalMs
    $p.InitialDelayMs = [int](Get-AcPropValue $obj 'InitialDelayMs' 0)
    $p.StartMode = [string](Get-AcPropValue $obj 'StartMode' 'Delayed')
    $p.Button = [string](Get-AcPropValue $obj 'Button' 'Left')
    $p.DoubleClick = [bool](Get-AcPropValue $obj 'DoubleClick' $false)
    $p.DoubleClickGapMs = [int](Get-AcPropValue $obj 'DoubleClickGapMs' 80)
    $p.MaxCycles = [long](Get-AcPropValue $obj 'MaxCycles' 0)
    $p.MaxClicks = [long](Get-AcPropValue $obj 'MaxClicks' 0)
    $p.MaxDurationSec = [double](Get-AcPropValue $obj 'MaxDurationSec' 0)
    $p.CyclePauseMs = [int](Get-AcPropValue $obj 'CyclePauseMs' 0)
    $p.TimingMode = [string](Get-AcPropValue $obj 'TimingMode' 'AfterClick')
    $p.CreatedUtc = [string](Get-AcPropValue $obj 'CreatedUtc' $p.CreatedUtc)
    $p.ModifiedUtc = [string](Get-AcPropValue $obj 'ModifiedUtc' $p.ModifiedUtc)

    $sorted = @(Get-AcPropValue $obj 'Points' @()) | Sort-Object { [int](Get-AcPropValue $_ 'Order' 0) }
    foreach ($pt in $sorted) {
        $id = [string](Get-AcPropValue $pt 'Id' '')
        if (-not $id) { $id = [guid]::NewGuid().ToString() }
        $cp = New-Object ACv3.ClickPoint
        $cp.Id = $id
        $cp.Name = [string]$pt.Name
        $cp.X = [int]$pt.X
        $cp.Y = [int]$pt.Y
        $cp.Enabled = [bool](Get-AcPropValue $pt 'Enabled' $true)
        $cp.DelayMs = [int](Get-AcPropValue $pt 'DelayMs' -1)
        if ([string](Get-AcPropValue $pt 'Action' 'Click') -eq 'Swipe') {
            $cp.Action = 'Swipe'
            $cp.EndX = [int](Get-AcPropValue $pt 'EndX' $cp.X)
            $cp.EndY = [int](Get-AcPropValue $pt 'EndY' $cp.Y)
            $cp.SwipeMs = [int](Get-AcPropValue $pt 'SwipeMs' 300)
        }
        $p.Points.Add($cp)
    }
    Update-AcPointOrder $p.Points
    return $p
}

function ConvertTo-AcProfileJson {
    param([Parameter(Mandatory)]$ProfileObject)
    $points = @(foreach ($pt in $ProfileObject.Points) {
            $o = [ordered]@{
                Id      = $pt.Id
                Name    = $pt.Name
                X       = $pt.X
                Y       = $pt.Y
                Enabled = $pt.Enabled
                Order   = $pt.Order
                DelayMs = $pt.DelayMs
                Action  = $pt.Action
            }
            if ($pt.IsSwipe) { $o.EndX = $pt.EndX; $o.EndY = $pt.EndY; $o.SwipeMs = $pt.SwipeMs }
            $o
        })
    $data = [ordered]@{
        SchemaVersion    = 3
        Id               = $ProfileObject.Id
        Name             = $ProfileObject.Name
        Description      = $ProfileObject.Description
        IntervalMs       = $ProfileObject.IntervalMs
        InitialDelayMs   = $ProfileObject.InitialDelayMs
        StartMode        = $ProfileObject.StartMode
        Button           = $ProfileObject.Button
        DoubleClick      = $ProfileObject.DoubleClick
        DoubleClickGapMs = $ProfileObject.DoubleClickGapMs
        MaxCycles        = $ProfileObject.MaxCycles
        MaxClicks        = $ProfileObject.MaxClicks
        MaxDurationSec   = $ProfileObject.MaxDurationSec
        CyclePauseMs     = $ProfileObject.CyclePauseMs
        TimingMode       = $ProfileObject.TimingMode
        Points           = $points
        CreatedUtc       = $ProfileObject.CreatedUtc
        ModifiedUtc      = $ProfileObject.ModifiedUtc
        Generator        = "$script:AcProduct $script:AcVersion (Windows)"
    }
    # ConvertTo-Json en PS 5.1 convierte un arreglo de 1 elemento correctamente con -InputObject
    return (ConvertTo-Json -InputObject $data -Depth 6)
}

function Get-AcProfileList {
    <# Lista de perfiles disponibles (Nombre, Archivo, Puntos, Modificado). #>
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($f in (Get-ChildItem -LiteralPath $script:AcPaths.ProfilesDir -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        try {
            $obj = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
            $list.Add([pscustomobject]@{
                    Name     = [string]$obj.Name
                    File     = $f.Name
                    Points   = @(Get-AcPropValue $obj 'Points' @()).Count
                    Modified = $f.LastWriteTime
                    Valid    = ((Test-AcProfileObject -ProfileObject $obj).Count -eq 0)
                })
        }
        catch {
            $list.Add([pscustomobject]@{ Name = $f.BaseName; File = $f.Name; Points = 0; Modified = $f.LastWriteTime; Valid = $false })
        }
    }
    return @($list | Sort-Object Name)
}

function Get-AcProfile {
    param([Parameter(Mandatory)][string]$Name)
    $path = Get-AcProfilePath $Name
    if (-not (Test-Path -LiteralPath $path)) {
        # Busqueda por nombre interno (archivos renombrados manualmente)
        $match = Get-AcProfileList | Where-Object { $_.Name -ieq $Name } | Select-Object -First 1
        if ($null -eq $match) { throw "Perfil no encontrado: $Name" }
        $path = Join-Path $script:AcPaths.ProfilesDir $match.File
    }
    $json = Get-Content -LiteralPath $path -Raw -Encoding UTF8
    return ConvertFrom-AcProfileJson -Json $json
}

function Save-AcProfile {
    param([Parameter(Mandatory)]$ProfileObject)
    $ProfileObject.ModifiedUtc = (Get-Date).ToUniversalTime().ToString('o')
    Update-AcPointOrder $ProfileObject.Points
    $json = ConvertTo-AcProfileJson $ProfileObject
    # Re-validacion del JSON generado antes de escribir
    $errors = Test-AcProfileObject -ProfileObject ($json | ConvertFrom-Json)
    if ($errors.Count -gt 0) { throw ('No se guarda un perfil invalido: ' + ($errors -join ' ')) }
    Write-AcTextFileAtomic -Path (Get-AcProfilePath $ProfileObject.Name) -Content $json
    return $true
}

function Test-AcProfileExists {
    param([Parameter(Mandatory)][string]$Name)
    if (Test-Path -LiteralPath (Get-AcProfilePath $Name)) { return $true }
    return [bool](Get-AcProfileList | Where-Object { $_.Name -ieq $Name })
}

function New-AcProfile {
    param([Parameter(Mandatory)][string]$Name, [string]$Description = '')
    if (Test-AcProfileExists $Name) { throw "Ya existe un perfil llamado '$Name'." }
    $p = New-AcProfileObject -Name $Name -Description $Description
    Save-AcProfile $p | Out-Null
    Write-AcLog -Level Info -Message "Perfil creado: $Name."
    return $p
}

function Rename-AcProfile {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$NewName)
    if (-not (Test-AcName $NewName)) { throw "Nombre invalido: '$NewName'." }
    if ($Name -ine $NewName -and (Test-AcProfileExists $NewName)) { throw "Ya existe un perfil llamado '$NewName'." }
    $p = Get-AcProfile $Name
    $oldPath = Get-AcProfilePath $p.Name
    $p.Name = $NewName.Trim()
    Save-AcProfile $p | Out-Null
    $newPath = Get-AcProfilePath $p.Name
    if ($oldPath -ne $newPath -and (Test-Path -LiteralPath $oldPath)) { Remove-Item -LiteralPath $oldPath -Force }
    $cfg = Get-AcConfig
    if ($cfg.ActiveProfile -ieq $Name) { $cfg.ActiveProfile = $p.Name; Save-AcConfig | Out-Null }
    Write-AcLog -Level Info -Message "Perfil renombrado: $Name -> $NewName."
    return $p
}

function Copy-AcProfile {
    param([Parameter(Mandatory)][string]$Name, [string]$NewName)
    if (-not $NewName) { $NewName = Get-AcUniqueProfileName "$Name (copia)" }
    if (Test-AcProfileExists $NewName) { throw "Ya existe un perfil llamado '$NewName'." }
    $p = Get-AcProfile $Name
    $p.Id = [guid]::NewGuid().ToString()
    $p.Name = $NewName
    foreach ($pt in $p.Points) { $pt.Id = [guid]::NewGuid().ToString() }
    $p.CreatedUtc = (Get-Date).ToUniversalTime().ToString('o')
    Save-AcProfile $p | Out-Null
    Write-AcLog -Level Info -Message "Perfil duplicado: $Name -> $NewName."
    return $p
}

function Remove-AcProfile {
    param([Parameter(Mandatory)][string]$Name)
    $path = Get-AcProfilePath $Name
    if (-not (Test-Path -LiteralPath $path)) {
        $match = Get-AcProfileList | Where-Object { $_.Name -ieq $Name } | Select-Object -First 1
        if ($null -eq $match) { throw "Perfil no encontrado: $Name" }
        $path = Join-Path $script:AcPaths.ProfilesDir $match.File
    }
    Remove-Item -LiteralPath $path -Force
    Write-AcLog -Level Info -Message "Perfil eliminado: $Name."
    $remaining = @(Get-AcProfileList)
    if ($remaining.Count -eq 0) { New-AcProfile -Name 'Pruebas' | Out-Null }
    $cfg = Get-AcConfig
    if ($cfg.ActiveProfile -ieq $Name) {
        $cfg.ActiveProfile = (@(Get-AcProfileList)[0]).Name
        Save-AcConfig | Out-Null
    }
}

function Get-AcUniqueProfileName {
    param([Parameter(Mandatory)][string]$BaseName)
    $b = $BaseName
    if ($b.Length -gt 54) { $b = $b.Substring(0, 54) }
    $candidate = $b
    $i = 2
    while (Test-AcProfileExists $candidate) { $candidate = "$b $i"; $i++ }
    return $candidate
}

function Export-AcProfile {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Path)
    $p = Get-AcProfile $Name
    Write-AcTextFileAtomic -Path $Path -Content (ConvertTo-AcProfileJson $p)
    Write-AcLog -Level Info -Message "Perfil exportado: $Name."
    return $Path
}

function Import-AcProfile {
    <#
    Importa y valida un perfil. Si el nombre ya existe, se crea uno unico.
    Los puntos fuera de los monitores actuales se importan desactivados.
    #>
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { throw "Archivo no encontrado: $Path" }
    $fi = Get-Item -LiteralPath $Path
    if ($fi.Length -gt 2MB) { throw 'El archivo supera 2 MB; no parece un perfil.' }
    $json = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    $p = ConvertFrom-AcProfileJson -Json $json
    if (Test-AcProfileExists $p.Name) { $p.Name = Get-AcUniqueProfileName "$($p.Name) (importado)" }
    $p.Id = [guid]::NewGuid().ToString()
    $disabled = 0
    foreach ($pt in $p.Points) {
        if ($pt.Enabled -and (-not (Test-AcCoordinate $pt.X $pt.Y) -or ($pt.IsSwipe -and -not (Test-AcCoordinate $pt.EndX $pt.EndY)))) { $pt.Enabled = $false; $disabled++ }
    }
    Save-AcProfile $p | Out-Null
    Write-AcLog -Level Info -Message "Perfil importado: $($p.Name). Puntos desactivados por estar fuera de pantalla: $disabled."
    return [pscustomobject]@{ Profile = $p; DisabledPoints = $disabled }
}

function Initialize-AcProfiles {
    <# Crea perfiles de ejemplo la primera vez y carga el perfil activo. #>
    if (@(Get-AcProfileList).Count -eq 0) {
        foreach ($n in @('Trabajo', 'Navegacion', 'Pruebas')) { New-AcProfile -Name $n | Out-Null }
        $p = Get-AcProfile 'Pruebas'
        $p.Description = 'Perfil seguro para validar: 5 ciclos, 1 s.'
        $p.IntervalMs = 1000
        $p.MaxCycles = 5
        Save-AcProfile $p | Out-Null
    }
    $cfg = Get-AcConfig
    try { $script:AcCurrentProfile = Get-AcProfile $cfg.ActiveProfile }
    catch {
        $first = @(Get-AcProfileList | Where-Object { $_.Valid })[0]
        if ($null -eq $first) { $script:AcCurrentProfile = New-AcProfile -Name (Get-AcUniqueProfileName 'Pruebas') }
        else { $script:AcCurrentProfile = Get-AcProfile $first.Name }
        $cfg.ActiveProfile = $script:AcCurrentProfile.Name
        Save-AcConfig | Out-Null
    }
    return $script:AcCurrentProfile
}

function Select-AcProfile {
    param([Parameter(Mandatory)][string]$Name)
    $script:AcCurrentProfile = Get-AcProfile $Name
    $cfg = Get-AcConfig
    $cfg.ActiveProfile = $script:AcCurrentProfile.Name
    Save-AcConfig | Out-Null
    Write-AcLog -Level Info -Message "Perfil activo: $Name."
    return $script:AcCurrentProfile
}

function Get-AcCurrentProfile { return $script:AcCurrentProfile }

function Save-AcCurrentProfile {
    if ($null -ne $script:AcCurrentProfile) { Save-AcProfile $script:AcCurrentProfile | Out-Null }
}
