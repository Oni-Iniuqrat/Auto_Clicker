<#
.SYNOPSIS
    Capa 4 - Aislamiento (Windows).

.DESCRIPTION
    Copia la aplicacion a una carpeta temporal, ejecuta comandos no interactivos
    (sin clics: simulacion) y verifica:
      1. Que solo escribe dentro de su propia carpeta (Profiles, Logs, config.json).
      2. Que no crea entradas de inicio automatico (Run/RunOnce, carpeta Inicio,
         tareas programadas con su nombre).
      3. Que no deja archivos en %APPDATA%, %LOCALAPPDATA% ni %TEMP% con su nombre.
.EXAMPLE
    .\Test-Isolation.ps1 -AppPath ..\..\App
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$AppPath)
$ErrorActionPreference = 'Stop'
$problems = New-Object System.Collections.Generic.List[string]
$root = (Resolve-Path -LiteralPath $AppPath).Path
$tmp = Join-Path $env:TEMP ('acv3-iso-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
Copy-Item -LiteralPath $root -Destination $tmp -Recurse
# Ruta larga real (TEMP puede venir en formato corto 8.3 y no coincidir con FullName)
$tmp = (Get-Item -LiteralPath $tmp).FullName
Remove-Item -LiteralPath (Join-Path $tmp 'config.json') -ErrorAction SilentlyContinue
Get-ChildItem (Join-Path $tmp 'Profiles') -Filter *.json -ErrorAction SilentlyContinue | Remove-Item
$before = @(Get-ChildItem -LiteralPath $tmp -Recurse | ForEach-Object { $_.FullName.Substring($tmp.Length) })

function Get-Footprint {
    $items = @()
    foreach ($base in @($env:APPDATA, $env:LOCALAPPDATA, $env:TEMP)) {
        if ($base) { $items += @(Get-ChildItem -LiteralPath $base -Filter '*autoclicker*' -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notlike "$tmp*" } | ForEach-Object FullName) }
    }
    $run = @()
    foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce') {
        $p = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
        if ($p) { $run += @($p.PSObject.Properties | Where-Object { "$($_.Value)" -match 'AutoClicker' } | ForEach-Object { "$k\$($_.Name)" }) }
    }
    $startup = @(Get-ChildItem -LiteralPath ([Environment]::GetFolderPath('Startup')) -Filter '*AutoClicker*' -ErrorAction SilentlyContinue | ForEach-Object FullName)
    $tasks = @()
    try { $tasks = @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskName -match 'AutoClicker' } | ForEach-Object TaskName) } catch { Write-Verbose 'ScheduledTasks no disponible' }
    return @($items + $run + $startup + $tasks)
}

$footBefore = Get-Footprint
$ps = Join-Path $PSHOME 'powershell.exe'
$script = Join-Path $tmp 'AutoClicker.ps1'
foreach ($cmd in @(
        @('-Command', 'list-profiles'),
        @('-Command', 'new-profile', '-ProfileName', 'Aislado'),
        @('-Command', 'info'),
        @('-Command', 'verify'))) {
    & $ps -NoProfile -ExecutionPolicy Bypass -File $script @cmd | Out-Null
    if ($LASTEXITCODE -gt 1) { $problems.Add("Fallo al ejecutar: $($cmd -join ' ') (codigo $LASTEXITCODE)") }
}
$after = @(Get-ChildItem -LiteralPath $tmp -Recurse | ForEach-Object { $_.FullName.Substring($tmp.Length) })
$new = @($after | Where-Object { $before -notcontains $_ })
$allowed = '^\\(config\.json|Profiles(\\.*)?|Logs(\\.*)?)$'
foreach ($n in $new) { if ($n -notmatch $allowed) { $problems.Add("Escritura no esperada en la carpeta de la app: $n") } }
$footAfter = Get-Footprint
foreach ($f in $footAfter) { if ($footBefore -notcontains $f) { $problems.Add("Huella fuera de la carpeta portable: $f") } }

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "  ok  Archivos nuevos dentro de la carpeta portable: $($new.Count)"
if ($problems.Count -eq 0) {
    Write-Host '  ok  Sin inicio automatico, tareas programadas ni archivos en APPDATA/LOCALAPPDATA/TEMP.'
    Write-Host 'Aislamiento: conforme' -ForegroundColor Green
    exit 0
}
$problems | ForEach-Object { Write-Host "  !!  $_" -ForegroundColor Red }
Write-Host "Aislamiento: $($problems.Count) problema(s)" -ForegroundColor Red
exit 1
