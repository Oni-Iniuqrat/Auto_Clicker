<#
.SYNOPSIS
    Capa 1 - Integridad: verifica integrity.sha256 de una carpeta (Windows, sin Python).
.EXAMPLE
    .\Test-Manifest.ps1 -Path ..\..\App
.OUTPUTS
    Codigo de salida 0 = correcto, 1 = alterado o faltante, 2 = sin manifiesto.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Path, [string]$Manifest = 'integrity.sha256')
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $Path).Path
$m = Join-Path $root $Manifest
if (-not (Test-Path -LiteralPath $m)) { Write-Host "Sin manifiesto: $m" -ForegroundColor Yellow; exit 2 }
$fail = 0; $n = 0
foreach ($line in Get-Content -LiteralPath $m -Encoding UTF8) {
    if ($line -match '^\s*#' -or [string]::IsNullOrWhiteSpace($line)) { continue }
    if ($line -notmatch '^([0-9a-fA-F]{64})\s+\*?(.+)$') { Write-Host "Linea invalida: $line" -ForegroundColor Red; $fail++; continue }
    $expected = $Matches[1].ToLowerInvariant(); $rel = $Matches[2].Trim()
    if ($rel.StartsWith('/') -or ($rel.Split('/') -contains '..')) { Write-Host "Ruta no permitida: $rel" -ForegroundColor Red; $fail++; continue }
    $n++
    $full = Join-Path $root ($rel -replace '/', [IO.Path]::DirectorySeparatorChar)
    if (-not (Test-Path -LiteralPath $full)) { Write-Host "Falta: $rel" -ForegroundColor Red; $fail++; continue }
    if ((Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expected) { Write-Host "Modificado: $rel" -ForegroundColor Red; $fail++ }
}
if ($fail -eq 0) { Write-Host "Integridad correcta ($n archivos)." -ForegroundColor Green; exit 0 }
Write-Host "Integridad comprometida: $fail problema(s) en $n archivos." -ForegroundColor Red
exit 1
