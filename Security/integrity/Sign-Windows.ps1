<#
.SYNOPSIS
    Capa 1 - Firma digital Authenticode de los scripts de App (Windows).

.DESCRIPTION
    Firma AutoClicker.ps1 y Modules\*.ps1 con un certificado de firma de codigo.
    Despues de firmar, regenere el manifiesto (New-Manifest.ps1), porque la
    firma modifica los archivos.

    Opciones de certificado:
      -Thumbprint   Certificado ya instalado en Cert:\CurrentUser\My
      -PfxPath      Archivo .pfx (se pide la contrasena de forma segura)
      -CreateTestCertificate  Crea un certificado AUTOFIRMADO solo para pruebas
                    locales (no sirve para distribuir: otros equipos no confian en el).

    El sellado de tiempo (-TimestampServer) es opcional y es la UNICA operacion
    de este proyecto que contacta un servidor externo; se omite si no se indica.

.EXAMPLE
    .\Sign-Windows.ps1 -AppPath ..\..\App -Thumbprint 0123ABCD...
.EXAMPLE
    .\Sign-Windows.ps1 -AppPath ..\..\App -CreateTestCertificate
#>
[CmdletBinding(DefaultParameterSetName = 'Thumb')]
param(
    [Parameter(Mandatory)][string]$AppPath,
    [Parameter(ParameterSetName = 'Thumb', Mandatory)][string]$Thumbprint,
    [Parameter(ParameterSetName = 'Pfx', Mandatory)][string]$PfxPath,
    [Parameter(ParameterSetName = 'Test', Mandatory)][switch]$CreateTestCertificate,
    [string]$TimestampServer
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $AppPath).Path

switch ($PSCmdlet.ParameterSetName) {
    'Thumb' { $cert = Get-Item -LiteralPath "Cert:\CurrentUser\My\$Thumbprint" }
    'Pfx' {
        $pfxPassword = Read-Host 'Contrasena del PFX' -AsSecureString
        # Constructor compatible con Windows PowerShell 5.1 (Get-PfxCertificate -Password solo existe en PS 7)
        $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2((Resolve-Path -LiteralPath $PfxPath).Path, $pfxPassword)
    }
    'Test' {
        Write-Host 'Creando certificado AUTOFIRMADO de prueba (solo para este equipo)...' -ForegroundColor Yellow
        $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=AutoClicker Secure Portable (PRUEBA)' `
            -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddYears(1)
        Write-Host "Huella: $($cert.Thumbprint)"
        Write-Host 'Para que Windows confie en el, importelo manualmente en "Editores de confianza" del usuario actual.' -ForegroundColor Yellow
    }
}
if (-not $cert.HasPrivateKey) { throw 'El certificado no tiene clave privada.' }

$files = @(Join-Path $root 'AutoClicker.ps1') + @(Get-ChildItem -LiteralPath (Join-Path $root 'Modules') -Filter *.ps1 | ForEach-Object FullName)
foreach ($f in $files) {
    $params = @{ FilePath = $f; Certificate = $cert; HashAlgorithm = 'SHA256' }
    if ($TimestampServer) { $params.TimestampServer = $TimestampServer }
    $r = Set-AuthenticodeSignature @params
    Write-Host ("{0,-12} {1}" -f $r.Status, (Split-Path $f -Leaf))
}
Write-Host ''
Write-Host 'Recuerde: Engine.cs y los XAML no admiten Authenticode; quedan protegidos por el manifiesto SHA-256.' -ForegroundColor DarkCyan
Write-Host 'Regenere el manifiesto: ..\integrity\New-Manifest.ps1 -Path' $root -ForegroundColor DarkCyan
