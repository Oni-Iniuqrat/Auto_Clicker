# ============================================================================
# AutoClicker Secure Portable v3.0 - Modulo Statistics
# Archivo: App/Modules/Statistics.ps1
# Historial de sesiones (Logs/sessions.csv) y exportacion CSV.
# Solo se registran datos del propio programa: nunca titulos de ventanas,
# nombres de procesos ni contenido de otras aplicaciones.
# ============================================================================

Set-StrictMode -Version 2.0

function Get-AcSessionsFile { return Join-Path $script:AcPaths.LogsDir 'sessions.csv' }

function Format-AcDuration {
    param([double]$Seconds)
    if ($Seconds -lt 0) { return '--:--:--' }
    $ts = [TimeSpan]::FromSeconds([math]::Floor($Seconds))
    return ('{0:00}:{1:00}:{2:00}' -f [math]::Floor($ts.TotalHours), $ts.Minutes, $ts.Seconds)
}

function Add-AcSessionRecord {
    param(
        [Parameter(Mandatory)][string]$ProfileName,
        [Parameter(Mandatory)][datetime]$StartedUtc,
        [Parameter(Mandatory)][long]$Cycles,
        [Parameter(Mandatory)][long]$Clicks,
        [long]$Skipped = 0,
        [Parameter(Mandatory)][double]$ActiveSeconds,
        [double]$WallSeconds = 0,
        [int]$IntervalMs = 0,
        [int]$Points = 0,
        [string]$EndReason = '',
        [bool]$DryRun = $false,
        [string]$Mode = 'GUI'
    )
    $record = [pscustomobject][ordered]@{
        StartLocal    = $StartedUtc.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')
        EndLocal      = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        Profile       = $ProfileName
        Mode          = $Mode
        Points        = $Points
        IntervalMs    = $IntervalMs
        Cycles        = $Cycles
        Clicks        = $Clicks
        Skipped       = $Skipped
        ActiveSeconds = [math]::Round($ActiveSeconds, 3)
        WallSeconds   = [math]::Round($WallSeconds, 3)
        DryRun        = $DryRun
        EndReason     = $EndReason
    }
    $file = Get-AcSessionsFile
    try {
        $record | Export-Csv -LiteralPath $file -NoTypeInformation -Append -Encoding UTF8 -Delimiter ';'
    }
    catch {
        Write-AcLog -Level Error -Message "No se pudo guardar la estadistica: $($_.Exception.Message)"
    }
    return $record
}

function Get-AcSessions {
    $file = Get-AcSessionsFile
    if (-not (Test-Path -LiteralPath $file)) { return @() }
    try { return @(Import-Csv -LiteralPath $file -Delimiter ';' -Encoding UTF8) }
    catch { return @() }
}

function Get-AcStatisticsSummary {
    $s = @(Get-AcSessions)
    $cycles = 0L; $clicks = 0L; $secs = 0.0
    foreach ($r in $s) {
        $c = 0L; $k = 0L; $d = 0.0
        if ([long]::TryParse([string]$r.Cycles, [ref]$c)) { $cycles += $c }
        if ([long]::TryParse([string]$r.Clicks, [ref]$k)) { $clicks += $k }
        if ([double]::TryParse([string]$r.ActiveSeconds, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { $secs += $d }
    }
    return [pscustomobject]@{
        Sessions     = $s.Count
        TotalCycles  = $cycles
        TotalClicks  = $clicks
        TotalSeconds = $secs
        TotalTime    = Format-AcDuration $secs
    }
}

function Export-AcStatisticsCsv {
    <# Exporta el historial (delimitador configurable; ';' abre bien en Excel en espanol). #>
    param([Parameter(Mandatory)][string]$Path, [string]$Delimiter = ';')
    $s = @(Get-AcSessions)
    if ($s.Count -eq 0) { throw 'No hay sesiones registradas para exportar.' }
    $s | Export-Csv -LiteralPath $Path -NoTypeInformation -Encoding UTF8 -Delimiter $Delimiter
    Write-AcLog -Level Info -Message "Estadisticas exportadas ($($s.Count) sesiones)."
    return $Path
}
