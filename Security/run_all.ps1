<#
.SYNOPSIS
    Capa de seguridad (Windows) - controles especificos de la version App.
.DESCRIPTION
    1. Integridad: estado de firma Authenticode y manifiesto de App (si existe).
    2. Conexiones: vigila la app en ejecucion (Watch-Connections.ps1).
    3. Aislamiento: escrituras, inicio automatico y huella (Test-Isolation.ps1).
    4. Si hay Python, ejecuta tambien run_all.py (privacidad y auditoria estatica).
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File Security\run_all.ps1
#>
[CmdletBinding()]
param([int]$NetworkSeconds = 15)
$ErrorActionPreference = 'Continue'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$app = Join-Path $root 'App'
$results = [ordered]@{}

Write-Host "`n== Capa 1 - Integridad ==" -ForegroundColor Cyan
$sig = Get-AuthenticodeSignature (Join-Path $app 'AutoClicker.ps1')
Write-Host "Firma de AutoClicker.ps1: $($sig.Status)"
if (Test-Path (Join-Path $app 'integrity.sha256')) {
    & (Join-Path $PSScriptRoot 'integrity\Test-Manifest.ps1') -Path $app
    $results['Integridad'] = ($LASTEXITCODE -eq 0)
}
else { Write-Host 'Sin manifiesto en App (copia de desarrollo). Use distribution\Build-WindowsRelease.ps1.'; $results['Integridad'] = $true }

Write-Host "`n== Capa 3 - Conexiones en ejecucion ==" -ForegroundColor Cyan
& (Join-Path $PSScriptRoot 'network\Watch-Connections.ps1') -AppPath $app -Seconds $NetworkSeconds
$results['Conexiones'] = ($LASTEXITCODE -eq 0)

Write-Host "`n== Capa 4 - Aislamiento ==" -ForegroundColor Cyan
& (Join-Path $PSScriptRoot 'isolation\Test-Isolation.ps1') -AppPath $app
$results['Aislamiento'] = ($LASTEXITCODE -eq 0)

$py = Get-Command python -ErrorAction SilentlyContinue
if (-not $py) { $py = Get-Command py -ErrorAction SilentlyContinue }
if ($py) {
    Write-Host "`n== Capas 2, 3 (estatica) - run_all.py ==" -ForegroundColor Cyan
    & $py.Source (Join-Path $PSScriptRoot 'run_all.py')
    $results['Privacidad y auditoria estatica'] = ($LASTEXITCODE -eq 0)
}
else { Write-Host "`nPython no disponible: omita o ejecute run_all.py en otro equipo / en CI." -ForegroundColor Yellow }

Write-Host "`nRESUMEN" -ForegroundColor Cyan
$fail = 0
foreach ($k in $results.Keys) {
    $ok = $results[$k]
    if (-not $ok) { $fail++ }
    Write-Host ("  {0,-34} {1}" -f $k, $(if ($ok) { 'Conforme' } else { 'REVISAR' })) -ForegroundColor $(if ($ok) { 'Green' } else { 'Red' })
}
exit $fail
