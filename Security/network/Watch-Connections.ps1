<#
.SYNOPSIS
    Capa 3 - Observa las conexiones de red de AutoClicker en ejecucion (Windows).

.DESCRIPTION
    Inicia la aplicacion en modo simulacion (sin clics) o vigila un proceso ya
    abierto, y registra cada conexion TCP/UDP del proceso durante N segundos.
    Resultado esperado: ninguna conexion.

.EXAMPLE
    .\Watch-Connections.ps1 -AppPath ..\..\App -Seconds 20
.EXAMPLE
    .\Watch-Connections.ps1 -ProcessId 1234 -Seconds 60
#>
[CmdletBinding()]
param(
    [string]$AppPath,
    [int]$ProcessId,
    [int]$Seconds = 20
)
$ErrorActionPreference = 'Stop'
$started = $null
if (-not $ProcessId) {
    if (-not $AppPath) { throw 'Indique -AppPath o -ProcessId.' }
    $root = (Resolve-Path -LiteralPath $AppPath).Path
    $tmp = Join-Path $env:TEMP ('acv3-net-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    Copy-Item -LiteralPath $root -Destination $tmp -Recurse
    $script = Join-Path $tmp 'AutoClicker.ps1'
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script`"", '-Command', 'info')
    $started = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $argList -PassThru -WindowStyle Minimized
    $ProcessId = $started.Id
}
$seen = @{}
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt $Seconds) {
    if (-not (Get-Process -Id $ProcessId -ErrorAction SilentlyContinue)) { break }
    foreach ($c in @(Get-NetTCPConnection -OwningProcess $ProcessId -ErrorAction SilentlyContinue)) {
        if ($c.RemoteAddress -in @('0.0.0.0', '::')) { continue }
        $seen["TCP $($c.RemoteAddress):$($c.RemotePort) $($c.State)"] = $true
    }
    foreach ($u in @(Get-NetUDPEndpoint -OwningProcess $ProcessId -ErrorAction SilentlyContinue)) {
        $seen["UDP local $($u.LocalAddress):$($u.LocalPort)"] = $true
    }
    Start-Sleep -Milliseconds 500
}
if ($started -and -not $started.HasExited) { Stop-Process -Id $started.Id -Force }
if ($seen.Count -eq 0) {
    Write-Host "Conexiones: ninguna durante $Seconds s (PID $ProcessId). Conforme." -ForegroundColor Green
    exit 0
}
Write-Host "Conexiones observadas (PID $ProcessId):" -ForegroundColor Red
$seen.Keys | Sort-Object | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
exit 1
