<#
.SYNOPSIS
    Capa 1 - Integridad: genera integrity.sha256 para una carpeta (Windows, sin Python).
.EXAMPLE
    .\New-Manifest.ps1 -Path ..\..\App
.NOTES
    Formato compatible con sha256sum y con Security/integrity/manifest.py.
    Excluye datos del usuario (config.json, Logs, Profiles).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [string]$Output = 'integrity.sha256'
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $Path).Path.TrimEnd('\', '/')
$exclude = @('integrity.sha256', 'integrity.sha256.asc', 'config.json', '*.tmp', '*.log', 'Thumbs.db', '.DS_Store', '*.pyc')
$excludeDirs = @('Logs', 'Profiles', 'data', '__pycache__')
$lines = New-Object System.Collections.Generic.List[string]
$lines.Add('# AutoClicker Secure Portable - manifiesto SHA-256 (sha256sum -c compatible)')
$files = Get-ChildItem -LiteralPath $root -Recurse -File | Sort-Object FullName
foreach ($f in $files) {
    $rel = $f.FullName.Substring($root.Length + 1).Replace('\', '/')
    $top = $rel.Split('/')[0]
    if ($excludeDirs -contains $top -and $rel.Contains('/')) { continue }
    if ($rel -like '*/__pycache__/*') { continue }
    if ($rel -eq 'tests/last-results.json') { continue }
    $skip = $false
    foreach ($p in $exclude) { if ($f.Name -like $p -or $rel -like $p) { $skip = $true; break } }
    if ($f.Name -like 'config.json.*') { $skip = $true }
    if ($skip) { continue }
    $hash = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $lines.Add("$hash  $rel")
}
$out = Join-Path $root $Output
[System.IO.File]::WriteAllText($out, (($lines -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
Write-Host ("Manifiesto: {0} ({1} archivos)" -f $out, ($lines.Count - 1)) -ForegroundColor Green
