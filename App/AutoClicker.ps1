<#
.SYNOPSIS
    AutoClicker Secure Portable v3.0 (Windows) - punto de entrada.

.DESCRIPTION
    Automatizacion de clics del mouse, portable, sin instalacion y sin red.
    Modos:
      GUI (predeterminado): interfaz WPF.
      CLI: menu interactivo de consola (opciones numericas, ENTER confirma,
           0 regresa / sale).
      -Command: comandos no interactivos para scripts y pruebas.

.EXAMPLE
    .\AutoClicker.ps1
.EXAMPLE
    .\AutoClicker.ps1 -Mode CLI
.EXAMPLE
    .\AutoClicker.ps1 -Command run -ProfileName Pruebas -Cycles 5 -Interval 0,5
.EXAMPLE
    .\AutoClicker.ps1 -Command simulate -ProfileName Trabajo -Duration 10

.NOTES
    Requiere Windows PowerShell 5.1 (o PowerShell 7 en Windows).
    Licencia MIT. https://github.com/Oni-Iniuqrat/Auto_Clicker
#>
[CmdletBinding()]
param(
    [ValidateSet('GUI', 'CLI')][string]$Mode = 'GUI',
    [string]$Command,
    [string]$ProfileName,
    [string]$Name,
    [Nullable[int]]$X,
    [Nullable[int]]$Y,
    [Nullable[long]]$Cycles,
    [Nullable[long]]$Clicks,
    [Nullable[double]]$Duration,
    [string]$Interval,
    [string]$OutFile,
    [string]$InputFile,
    [switch]$Immediate,
    [switch]$Yes,
    [switch]$NoIntegrityCheck
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$AppBase = $PSScriptRoot
if (-not $AppBase) { $AppBase = Split-Path -Parent $MyInvocation.MyCommand.Path }

# ----------------------------------------------------------------------------
# Plataforma
# ----------------------------------------------------------------------------
$isWin = ($env:OS -eq 'Windows_NT')
if (-not $isWin) {
    Write-Host 'Esta version es para Windows. En Linux use AppDeb y en macOS use AppMac.' -ForegroundColor Yellow
    exit 2
}

# WPF requiere un hilo STA. Windows PowerShell 5.1 lo usa por defecto en consola.
if ($Mode -eq 'GUI' -and -not $Command -and [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    $exe = (Get-Process -Id $PID).Path
    $argsList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', ('"{0}"' -f $MyInvocation.MyCommand.Path))
    Start-Process -FilePath $exe -ArgumentList $argsList
    exit 0
}

# ----------------------------------------------------------------------------
# Modulos (orden de carga = orden de dependencias)
# ----------------------------------------------------------------------------
$moduleOrder = @('Core', 'Validation', 'Mouse', 'Coordinates', 'Profiles', 'Statistics', 'Automation', 'Cli', 'Gui')
foreach ($m in $moduleOrder) {
    $file = Join-Path $AppBase "Modules\$m.ps1"
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Host "ERROR: falta el modulo $file" -ForegroundColor Red
        exit 1
    }
    . $file
}

$exitCode = 0
try {
    $integrity = Initialize-AcEnvironment -Base $AppBase -SkipIntegrity:$NoIntegrityCheck
    if ($integrity.Status -eq 'Mismatch') {
        Write-Host 'ADVERTENCIA DE INTEGRIDAD: hay archivos modificados respecto al manifiesto:' -ForegroundColor Red
        foreach ($f in $integrity.Failures) { Write-Host "  - $f" -ForegroundColor Red }
        Write-Host 'Si no realizo estos cambios, descargue de nuevo la aplicacion desde la fuente oficial.' -ForegroundColor Yellow
        if (-not $Command) { [void](Read-Host 'ENTER para continuar bajo su responsabilidad, o cierre la ventana') }
    }

    if ($Command) {
        $exitCode = @(Invoke-AcCliCommand -Command $Command -ProfileName $ProfileName -Name $Name -X $X -Y $Y -Cycles $Cycles -Clicks $Clicks `
            -Duration $Duration -Interval $Interval -OutFile $OutFile -InputFile $InputFile -Immediate:$Immediate -Yes:$Yes)[-1]
    }
    elseif ($Mode -eq 'CLI') {
        Start-AcCliMenu
    }
    else {
        Write-Host "$script:AcProduct v$script:AcVersion - interfaz grafica abierta." -ForegroundColor Cyan
        Write-Host 'Esta consola muestra mensajes del programa. Cierre la ventana principal para salir.' -ForegroundColor DarkGray
        Start-AcGui
    }
}
catch {
    $exitCode = 1
    $msg = $_.Exception.Message
    try { Write-AcLog -Level Error -Message ("Error fatal: $msg | " + $_.ScriptStackTrace) } catch { Write-Verbose 'log' }
    Write-Host ''
    Write-Host "ERROR: $msg" -ForegroundColor Red
    Write-Host 'Consulte la carpeta Logs para mas detalles.' -ForegroundColor Yellow
}
finally {
    try { if ('ACv3.Mouse' -as [type]) { [ACv3.Mouse]::ReleaseAll() } } catch { Write-Verbose 'release' }
}
exit $exitCode
