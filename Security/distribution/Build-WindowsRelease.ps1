<#
.SYNOPSIS
    Capa 5 - Construye el paquete portable de Windows sin necesidad de Python.

.DESCRIPTION
    Copia App en una carpeta limpia (sin pruebas, registros, perfiles personales
    ni config.json), agrega LICENSE, guia y perfiles de ejemplo, genera el
    manifiesto SHA-256, comprueba que no haya archivos internos o secretos
    evidentes y crea el .zip junto con su hash.

.EXAMPLE
    .\Build-WindowsRelease.ps1
.EXAMPLE
    .\Build-WindowsRelease.ps1 -SignThumbprint 0123ABCD...   # firma Authenticode antes del manifiesto
#>
[CmdletBinding()]
param([string]$OutDir, [string]$SignThumbprint)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (-not $OutDir) { $OutDir = Join-Path $root 'dist' }
$version = (Get-Content (Join-Path $root 'VERSION') -Raw).Trim()
$name = "AutoClicker-Secure-Portable-$version-Windows"
$stage = Join-Path $OutDir "staging\$name"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null

Copy-Item (Join-Path $root 'App\*') $stage -Recurse -Exclude 'tests', 'config.json', '*.log'
foreach ($d in 'tests', 'Logs', 'Profiles') { Remove-Item (Join-Path $stage $d) -Recurse -Force -ErrorAction SilentlyContinue }
foreach ($d in 'Logs', 'Profiles') {
    New-Item -ItemType Directory (Join-Path $stage $d) | Out-Null
    Set-Content (Join-Path $stage "$d\LEEME.txt") "Carpeta de datos del usuario ($d). Se llena con el uso." -Encoding UTF8
}
New-Item -ItemType Directory (Join-Path $stage 'Ejemplos') | Out-Null
Copy-Item (Join-Path $root 'shared\profiles\*.json') (Join-Path $stage 'Ejemplos')
Copy-Item (Join-Path $root 'LICENSE') $stage
Copy-Item (Join-Path $root 'docs\USER-GUIDE.md') (Join-Path $stage 'LEEME.md')

if ($SignThumbprint) { & (Join-Path $root 'Security\integrity\Sign-Windows.ps1') -AppPath $stage -Thumbprint $SignThumbprint }

# Controles de limpieza (Capa 2 y 5)
$bad = @(Get-ChildItem $stage -Recurse -Force | Where-Object {
        $_.Name -in @('config.json', 'last-results.json', '.env', 'sessions.csv') -or $_.Extension -in @('.pfx', '.pem', '.key', '.log') -or $_.FullName -match '\\tests\\'
    })
$secretRx = 'sk-ant-[A-Za-z0-9_\-]{20,}|ghp_[A-Za-z0-9]{36,}|AKIA[0-9A-Z]{16}|-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY'   # secrets-scan: ignore
$secrets = @(Get-ChildItem $stage -Recurse -File | Select-String -Pattern $secretRx -ErrorAction SilentlyContinue)
if ($bad.Count -gt 0 -or $secrets.Count -gt 0) {
    $bad | ForEach-Object { Write-Host "Archivo interno no permitido: $($_.FullName)" -ForegroundColor Red }
    $secrets | ForEach-Object { Write-Host "Posible credencial: $($_.Path):$($_.LineNumber)" -ForegroundColor Red }
    throw 'Distribucion bloqueada por los controles de seguridad.'
}

& (Join-Path $root 'Security\integrity\New-Manifest.ps1') -Path $stage
$zip = Join-Path $OutDir "$name.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path $stage -DestinationPath $zip
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLowerInvariant()
"$hash  $name.zip" | Set-Content (Join-Path $OutDir "$name.zip.sha256") -Encoding ASCII
Write-Host "Paquete: $zip" -ForegroundColor Green
Write-Host "SHA-256: $hash"
