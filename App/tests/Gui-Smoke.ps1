<#
.SYNOPSIS
    Prueba de humo de la GUI WPF (Windows): abre la ventana real, recorre las
    pestanas, agrega puntos, ejecuta una simulacion desde la interfaz, cambia de
    tema y guarda capturas PNG de cada vista.

.DESCRIPTION
    Requiere Windows con escritorio interactivo y un hilo STA:
      powershell -NoProfile -STA -ExecutionPolicy Bypass -File tests\Gui-Smoke.ps1 -OutDir C:\temp\capturas
    Codigo de salida: 0 = correcto.
#>
[CmdletBinding()]
param(
    [string]$OutDir = (Join-Path ([System.IO.Path]::GetTempPath()) 'acv3-gui'),
    [switch]$EmitBase64   # imprime las capturas JPEG en base64 (para revisarlas desde el registro de CI)
)
$ErrorActionPreference = 'Stop'
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') { throw 'Ejecute con powershell -STA.' }
$AppBase = Split-Path -Parent $PSScriptRoot
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('acv3-gui-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
Copy-Item -LiteralPath $AppBase -Destination $tmp -Recurse
Remove-Item -LiteralPath (Join-Path $tmp 'tests') -Recurse -Force
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

foreach ($m in 'Core', 'Validation', 'Mouse', 'Coordinates', 'Profiles', 'Statistics', 'Automation', 'Cli', 'Gui') {
    . (Join-Path (Join-Path $tmp 'Modules') "$m.ps1")
}

function Invoke-AcDoEvents {
    param([int]$Milliseconds = 50)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    do {
        $frame = New-Object System.Windows.Threading.DispatcherFrame
        $cb = [System.Windows.Threading.DispatcherOperationCallback] { param($f) $f.Continue = $false; return $null }
        [void][System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, $cb, $frame)
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
        Start-Sleep -Milliseconds 10
    } while ($sw.ElapsedMilliseconds -lt $Milliseconds)
}

function Save-AcCapture {
    param([string]$Name)
    $w = $script:AcWindow
    $w.UpdateLayout()
    $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap([int]$w.ActualWidth, [int]$w.ActualHeight, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($w)
    $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $path = Join-Path $OutDir "$Name.png"
    $fs = [System.IO.File]::Create($path)
    try { $enc.Save($fs) } finally { $fs.Close() }
    Write-Host "  captura: $path"
    if ($EmitBase64) {
        $jpg = New-Object System.Windows.Media.Imaging.JpegBitmapEncoder
        $jpg.QualityLevel = 70
        $jpg.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
        $ms = New-Object System.IO.MemoryStream
        $jpg.Save($ms)
        $b64 = [Convert]::ToBase64String($ms.ToArray())
        Write-Host "BEGIN-IMG $Name"
        for ($i = 0; $i -lt $b64.Length; $i += 3000) { Write-Host $b64.Substring($i, [math]::Min(3000, $b64.Length - $i)) }
        Write-Host "END-IMG $Name"
    }
}

$failures = 0
function Check { param([bool]$Cond, [string]$Msg) if ($Cond) { Write-Host "  [PASS] $Msg" -ForegroundColor Green } else { Write-Host "  [FAIL] $Msg" -ForegroundColor Red; $script:failures++ } }

try {
    $null = Initialize-AcEnvironment -Base $tmp -SkipIntegrity
    $w = New-AcMainWindow
    $w.WindowStartupLocation = 'Manual'; $w.Left = 0; $w.Top = 0
    $w.Show()
    Invoke-AcDoEvents 800

    Check ($script:ui.PointsTab.Content -is [System.Windows.Controls.Grid]) 'Pestana Puntos contiene el editor (no texto)'
    Check ($script:ui.SettingsTab.Content -is [System.Windows.Controls.ScrollViewer]) 'Pestana Configuracion cargada'
    Check ($script:AcWindow.Resources['BgBrush'] -is [System.Windows.Media.SolidColorBrush]) 'Recursos de tema son Brush reales'
    Check ($script:ui.ProfileCombo.Items.Count -ge 3) 'Perfiles de ejemplo en el selector'

    # Puntos dentro del primer monitor
    $m = @([ACv3.VirtualDesktop]::GetMonitors())[0]
    Add-AcPointFromUi -X ($m.Left + 120) -Y ($m.Top + 120) -Name 'GUI A'
    Add-AcPointFromUi -X ($m.Left + 300) -Y ($m.Top + 200) -Name 'GUI B'
    Invoke-AcDoEvents 300
    Check ((Get-AcCurrentProfile).Points.Count -ge 2) 'Puntos agregados desde la GUI'
    Check ($script:ui.PointsGrid.Items.Count -ge 2) 'Lista de puntos actualizada'

    $tabs = @($script:ui.MainTabs.Items)
    $names = @('1-ejecucion', '2-puntos', '3-perfiles', '4-configuracion', '5-registro')
    for ($i = 0; $i -lt $tabs.Count; $i++) {
        $script:ui.MainTabs.SelectedIndex = $i
        Invoke-AcDoEvents 400
        if ($i -eq 1) { Check ($script:ui.MapCanvas.Children.Count -ge 3) 'Mapa del escritorio virtual dibujado (monitores y puntos)' }
        Save-AcCapture $names[$i]
    }

    # Simulacion desde la interfaz (sin clics)
    $script:ui.MainTabs.SelectedIndex = 0
    $script:ui.IntervalPresetCombo.SelectedItem = '0.1 s'
    $script:ui.ImmediateCheck.IsChecked = $true
    $script:ui.MaxCyclesBox.Text = '4'
    Invoke-AcDoEvents 200
    Start-AcGuiRun -DryRun
    Invoke-AcDoEvents 250
    Save-AcCapture '6-simulacion-en-curso'
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ((Get-AcEngine).IsBusy -and $sw.ElapsedMilliseconds -lt 15000) { Invoke-AcDoEvents 100 }
    Invoke-AcDoEvents 400
    $snap = Get-AcEngineSnapshot
    Check ($snap.Cycles -eq 4) "Simulacion completa desde la GUI (ciclos: $($snap.Cycles), motivo: $($snap.EndReason))"
    Check ($script:ui.StartButton.IsEnabled) 'Controles reactivados al terminar'
    Check (@(Get-AcSessions).Count -ge 1) 'Sesion registrada en estadisticas'

    # Minimizar a la bandeja: oculta la ventana durante la simulacion y la restaura al terminar
    (Get-AcConfig).MinimizeToTray = $true
    $script:ui.MaxCyclesBox.Text = '3'
    Start-AcGuiRun -DryRun
    Invoke-AcDoEvents 300
    Check ((-not $w.IsVisible) -and $script:AcTray.Visible) 'Bandeja: ventana oculta e icono visible durante la ejecucion'
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ((Get-AcEngine).IsBusy -and $sw.ElapsedMilliseconds -lt 15000) { Invoke-AcDoEvents 100 }
    Invoke-AcDoEvents 500
    Check ($w.IsVisible -and -not $script:AcTray.Visible) 'Bandeja: ventana restaurada al terminar'
    (Get-AcConfig).MinimizeToTray = $false

    Set-AcTheme 'Light'
    Invoke-AcDoEvents 300
    Save-AcCapture '7-tema-claro'
    Check ($true) 'Cambio de tema sin errores'

    $script:AcUiTimer.Stop()
    $w.Close()
}
catch {
    Write-Host "  [FAIL] Excepcion: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
    $failures++
}
finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ("GUI: {0} fallo(s). Capturas en {1}" -f $failures, $OutDir)
exit $failures
