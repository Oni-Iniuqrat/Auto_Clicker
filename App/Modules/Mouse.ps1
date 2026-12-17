# ============================================================================
# AutoClicker Secure Portable v3.0 - Modulo Mouse
# Archivo: App/Modules/Mouse.ps1
# Envoltorios PowerShell sobre ACv3.Mouse / ACv3.Keyboard (Engine.cs).
# ============================================================================

Set-StrictMode -Version 2.0

function ConvertTo-AcButtonCode {
    param([string]$Button)
    switch ($Button) {
        'Right' { return 1 }
        'Middle' { return 2 }
        default { return 0 }
    }
}

function Get-AcCursorPosition {
    $p = [ACv3.Mouse]::GetPosition()
    return [pscustomobject]@{ X = [int]$p.X; Y = [int]$p.Y }
}

function Set-AcCursorPosition {
    <# Mueve el cursor sin hacer clic ("probar posicion"). Valida antes. #>
    param([Parameter(Mandatory)][int]$X, [Parameter(Mandatory)][int]$Y)
    if (-not (Test-AcCoordinate $X $Y)) {
        throw "La posicion ($X, $Y) esta fuera de los monitores."
    }
    $ok = [ACv3.Mouse]::MoveToVerified($X, $Y)
    Write-AcLog -Level Debug -Message "Cursor movido a ($X,$Y). Verificado: $ok"
    return $ok
}

function Clear-AcMouseButtons {
    <# Libera botones posiblemente presionados (parada / emergencia). #>
    try { [ACv3.Mouse]::ReleaseAll() } catch { Write-AcLog -Level Warn -Message "ReleaseAll: $($_.Exception.Message)" }
}

function Test-AcKeyDown {
    param([Parameter(Mandatory)][int]$VirtualKey)
    return [ACv3.Keyboard]::IsDown($VirtualKey)
}

function Wait-AcMouseRelease {
    param([int]$TimeoutMs = 5000)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (([ACv3.Keyboard]::IsDown(0x01) -or [ACv3.Keyboard]::IsDown(0x02) -or [ACv3.Keyboard]::IsDown(0x04)) -and $sw.ElapsedMilliseconds -lt $TimeoutMs) {
        Start-Sleep -Milliseconds 15
    }
}
