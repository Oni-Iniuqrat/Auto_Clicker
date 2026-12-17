# ============================================================================
# AutoClicker Secure Portable v3.0 - Modulo Automation
# Archivo: App/Modules/Automation.ps1
# Puente entre perfiles y el motor ACv3.ClickEngine (hilo independiente).
# La GUI y la CLI usan exactamente las mismas funciones.
# ============================================================================

Set-StrictMode -Version 2.0

$script:AcEngine = $null
$script:AcSessionMode = 'GUI'
$script:AcSessionRecorded = $true

function Get-AcEngine {
    if ($null -eq $script:AcEngine) { $script:AcEngine = New-Object ACv3.ClickEngine }
    return $script:AcEngine
}

function New-AcEnginePlan {
    <#
    Construye el plan a partir del perfil. Los parametros opcionales permiten
    sobrescribir limites desde la CLI sin modificar el perfil guardado.
    #>
    param(
        [Parameter(Mandatory)]$ProfileObject,
        [Nullable[long]]$Cycles,
        [Nullable[long]]$Clicks,
        [Nullable[double]]$DurationSec,
        [Nullable[int]]$IntervalMs,
        [switch]$Immediate,
        [switch]$DryRun
    )
    $cfg = Get-AcConfig
    $plan = New-Object ACv3.EnginePlan
    foreach ($pt in $ProfileObject.Points) { $plan.Points.Add($pt.Clone()) }
    $plan.IntervalMs = if ($null -ne $IntervalMs) { [int]$IntervalMs } else { [int]$ProfileObject.IntervalMs }
    $plan.InitialDelayMs = if ($Immediate -or $ProfileObject.StartMode -eq 'Immediate') { 0 } else { [int]$ProfileObject.InitialDelayMs }
    $plan.Button = ConvertTo-AcButtonCode $ProfileObject.Button
    $plan.DoubleClick = [bool]$ProfileObject.DoubleClick
    $plan.DoubleClickGapMs = [int]$ProfileObject.DoubleClickGapMs
    $plan.MaxCycles = if ($null -ne $Cycles) { [long]$Cycles } else { [long]$ProfileObject.MaxCycles }
    $plan.MaxClicks = if ($null -ne $Clicks) { [long]$Clicks } else { [long]$ProfileObject.MaxClicks }
    $plan.MaxDurationSec = if ($null -ne $DurationSec) { [double]$DurationSec } else { [double]$ProfileObject.MaxDurationSec }
    $plan.CyclePauseMs = [int]$ProfileObject.CyclePauseMs
    $plan.FixedRate = ($ProfileObject.TimingMode -eq 'FixedRate')
    $plan.StopKey = ConvertTo-AcVirtualKey $cfg.Hotkeys.Stop
    $plan.PauseKey = ConvertTo-AcVirtualKey $cfg.Hotkeys.Pause
    $plan.EmergencyKey = ConvertTo-AcVirtualKey $cfg.Hotkeys.Emergency
    $plan.PollHotkeys = $true
    $plan.SafetyMaxCycles = [long]$cfg.SafetyMaxCycles
    $plan.VerifyPosition = [bool]$cfg.VerifyPosition
    $plan.DryRun = [bool]$DryRun
    $plan.ProfileName = $ProfileObject.Name
    return $plan
}

function Test-AcPlanIsInfinite {
    param([Parameter(Mandatory)]$Plan)
    return ($Plan.MaxCycles -le 0 -and $Plan.MaxClicks -le 0 -and $Plan.MaxDurationSec -le 0)
}

function Get-AcPlanErrors {
    <# Devuelve siempre un arreglo (vacio si el plan es valido). Llamar como @(Get-AcPlanErrors $plan). #>
    param([Parameter(Mandatory)]$Plan)
    return @([ACv3.ClickEngine]::Validate($Plan))
}

function Start-AcAutomation {
    <# Inicia el motor de forma asincrona. Devuelve el motor. #>
    param([Parameter(Mandatory)]$Plan, [string]$Mode = 'GUI')
    $engine = Get-AcEngine
    if ($engine.IsBusy) { throw 'Ya hay una automatizacion en curso.' }
    $errors = @(Get-AcPlanErrors $Plan)
    if ($errors.Count -gt 0) { throw ($errors -join ' ') }
    $script:AcSessionMode = $Mode
    $script:AcSessionRecorded = $false
    $engine.Start($Plan)
    Write-AcLog -Level Info -Message ("Automatizacion iniciada ({0}). Perfil: {1}. Intervalo: {2}. Puntos activos: {3}." -f $Mode, $Plan.ProfileName, (Format-AcInterval $Plan.IntervalMs), @($Plan.Points | Where-Object { $_.Enabled }).Count)
    return $engine
}

function Stop-AcAutomation {
    param([switch]$Emergency, [string]$Reason = 'Detenido por el usuario')
    $engine = Get-AcEngine
    if ($Emergency) { $engine.Emergency() } else { $engine.Stop($Reason) }
    Clear-AcMouseButtons
}

function Switch-AcAutomationPause {
    (Get-AcEngine).TogglePause()
}

function Receive-AcEngineEvents {
    <# Vuelca los eventos del motor al registro. Llamar periodicamente. #>
    $engine = Get-AcEngine
    foreach ($e in $engine.DrainEvents()) {
        $parts = $e.Split([char[]]'|', 3)
        if ($parts.Count -lt 3) { Write-AcLog -Level Info -Message $e; continue }
        $lvl = switch ($parts[1]) { 'ERROR' { 'Error' } 'WARN' { 'Warn' } 'DEBUG' { 'Debug' } default { 'Info' } }
        Write-AcLog -Level $lvl -Message ("[motor {0}] {1}" -f $parts[0], $parts[2])
    }
}

function Get-AcEngineSnapshot {
    <# Estado legible para GUI/CLI. #>
    $e = Get-AcEngine
    $plan = $e.Plan
    $stateNames = @{
        Idle = 'Inactivo'; Waiting = 'Espera inicial'; Running = 'En ejecución'; Paused = 'Pausado'
        Stopping = 'Deteniendo'; Finished = 'Finalizado'; Error = 'Error'
    }
    $state = [string]$e.State
    $remainingSession = $e.SessionRemainingSec
    return [pscustomobject]@{
        State            = $state
        StateText        = $stateNames[$state]
        IsBusy           = $e.IsBusy
        IsPaused         = $e.IsPaused
        Cycles           = $e.Cycles
        Clicks           = $e.Clicks
        Skipped          = $e.Skipped
        CurrentPoint     = $e.CurrentPoint
        Phase            = $e.Phase
        RemainingMs      = $e.RemainingMs
        PhaseTotalMs     = $e.PhaseTotalMs
        ActiveSeconds    = $e.ActiveElapsed.TotalSeconds
        WallSeconds      = $e.WallElapsed.TotalSeconds
        SessionRemaining = $remainingSession
        Elapsed          = Format-AcDuration $e.ActiveElapsed.TotalSeconds
        Remaining        = if ($remainingSession -lt 0) { 'Sin limite' } else { Format-AcDuration ([math]::Ceiling($remainingSession)) }
        IntervalMs       = if ($null -ne $plan) { $plan.IntervalMs } else { 0 }
        EndReason        = $e.EndReason
        LastError        = $e.LastError
    }
}

function Complete-AcSession {
    <# Registra la sesion una sola vez cuando el motor termina. #>
    $e = Get-AcEngine
    if ($script:AcSessionRecorded -or $e.IsBusy -or $null -eq $e.Plan) { return $null }
    $script:AcSessionRecorded = $true
    Receive-AcEngineEvents
    return Add-AcSessionRecord -ProfileName $e.Plan.ProfileName -StartedUtc $e.StartedUtc -Cycles $e.Cycles -Clicks $e.Clicks `
        -Skipped $e.Skipped -ActiveSeconds $e.ActiveElapsed.TotalSeconds -WallSeconds $e.WallElapsed.TotalSeconds `
        -IntervalMs $e.Plan.IntervalMs -Points @($e.Plan.Points | Where-Object { $_.Enabled }).Count `
        -EndReason $e.EndReason -DryRun $e.Plan.DryRun -Mode $script:AcSessionMode
}
