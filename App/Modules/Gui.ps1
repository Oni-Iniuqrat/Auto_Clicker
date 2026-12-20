# ============================================================================
# AutoClicker Secure Portable v3.0 - Modulo GUI (WPF)
# Archivo: App/Modules/Gui.ps1
# La ventana nunca ejecuta clics en su propio hilo: el motor corre en un hilo
# independiente (ACv3.ClickEngine) y un DispatcherTimer refresca la vista.
# ============================================================================

Set-StrictMode -Version 2.0

$script:ui = @{}
$script:AcWindow = $null
$script:AcUiTimer = $null
$script:AcCaptureTimer = $null
$script:AcCapture = $null
$script:AcTray = $null
$script:AcWasBusy = $false
$script:AcLoadingUi = $false
$script:AcLogShown = 0
$script:AcCursorMarker = $null
$script:AcMapLayout = $null

$script:AcThemePalettes = @{
    Dark  = @{
        BgBrush = '#16181D'; PanelBrush = '#1E2128'; CardBrush = '#262A33'; InputBrush = '#2E333D'
        FgBrush = '#E8EAED'; MutedBrush = '#9AA0A6'; LineBrush = '#3A3F4B'; AccentBrush = '#4C8DFF'
        OkBrush = '#2EBD6B'; WarnBrush = '#F0A429'; ErrBrush = '#E5484D'; IdleBrush = '#6B7280'
    }
    Light = @{
        BgBrush = '#F3F4F6'; PanelBrush = '#FFFFFF'; CardBrush = '#E9ECF1'; InputBrush = '#FFFFFF'
        FgBrush = '#111827'; MutedBrush = '#5F6773'; LineBrush = '#C9CED6'; AccentBrush = '#1F6FEB'
        OkBrush = '#16A34A'; WarnBrush = '#D97706'; ErrBrush = '#DC2626'; IdleBrush = '#9CA3AF'
    }
}

# ----------------------------------------------------------------------------
# CARGA DE XAML
# ----------------------------------------------------------------------------

function Import-AcXaml {
    param([Parameter(Mandatory)][string]$File)
    $path = Join-Path $script:AcPaths.UI $File
    if (-not (Test-Path -LiteralPath $path)) { throw "No se encuentra $path" }
    $text = Get-Content -LiteralPath $path -Raw -Encoding UTF8
    # Seguridad: los XAML se cargan sin x:Class ni manejadores de eventos en linea.
    $text = $text -replace '\sx:Class="[^"]*"', ''
    [xml]$xml = $text
    $reader = New-Object System.Xml.XmlNodeReader $xml
    $root = [Windows.Markup.XamlReader]::Load($reader)
    $nodes = $xml.SelectNodes('//*[@*[local-name()="Name"]]')
    foreach ($n in $nodes) {
        $name = $n.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml')
        if (-not $name) { $name = $n.GetAttribute('Name') }
        if ($name) {
            $el = $root.FindName($name)
            if ($null -ne $el) { $script:ui[$name] = $el }
        }
    }
    return $root
}

function Invoke-AcUi {
    <# Ejecuta un manejador capturando errores para que la GUI no se cierre. #>
    param([Parameter(Mandatory)][scriptblock]$Action)
    try { & $Action }
    catch {
        Write-AcLog -Level Error -Message $_.Exception.Message
        [void][System.Windows.MessageBox]::Show($_.Exception.Message, 'AutoClicker', 'OK', 'Warning')
    }
}

function Show-AcConfirm {
    param([string]$Message, [string]$Title = 'Confirmar')
    $r = [System.Windows.MessageBox]::Show($Message, $Title, 'YesNo', 'Warning')
    return ($r -eq [System.Windows.MessageBoxResult]::Yes)
}

function Show-AcInput {
    <# Cuadro de entrada simple (sin dependencias de VisualBasic). #>
    param([string]$Prompt, [string]$Title = 'AutoClicker', [string]$Default = '')
    $w = New-Object System.Windows.Window
    $w.Title = $Title; $w.Width = 420; $w.SizeToContent = 'Height'; $w.WindowStartupLocation = 'CenterOwner'
    $w.Owner = $script:AcWindow; $w.ResizeMode = 'NoResize'
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '14'
    $tb = New-Object System.Windows.Controls.TextBlock; $tb.Text = $Prompt; $tb.TextWrapping = 'Wrap'; $tb.Margin = '0,0,0,8'
    $box = New-Object System.Windows.Controls.TextBox; $box.Text = $Default; $box.Margin = '0,0,0,10'
    $btns = New-Object System.Windows.Controls.StackPanel; $btns.Orientation = 'Horizontal'; $btns.HorizontalAlignment = 'Right'
    $ok = New-Object System.Windows.Controls.Button; $ok.Content = 'Aceptar'; $ok.Width = 90; $ok.Margin = '0,0,8,0'; $ok.IsDefault = $true
    $cancel = New-Object System.Windows.Controls.Button; $cancel.Content = 'Cancelar'; $cancel.Width = 90; $cancel.IsCancel = $true
    $ok.Add_Click({ $w.DialogResult = $true })
    [void]$btns.Children.Add($ok); [void]$btns.Children.Add($cancel)
    [void]$sp.Children.Add($tb); [void]$sp.Children.Add($box); [void]$sp.Children.Add($btns)
    $w.Content = $sp.PSObject.BaseObject
    $w.Add_ContentRendered({ $box.Focus(); $box.SelectAll() })
    if ($w.ShowDialog()) { return $box.Text }
    return $null
}

# ----------------------------------------------------------------------------
# TEMA
# ----------------------------------------------------------------------------

function Set-AcTheme {
    param([ValidateSet('Dark', 'Light')][string]$Theme)
    $palette = $script:AcThemePalettes[$Theme]
    $converter = New-Object System.Windows.Media.BrushConverter
    foreach ($k in $palette.Keys) {
        $brush = $converter.ConvertFromString($palette[$k])
        $brush.Freeze()
        # BaseObject: el diccionario de recursos debe recibir el Brush real, no el envoltorio PSObject.
        $script:AcWindow.Resources[$k] = $brush.PSObject.BaseObject
    }
    if ($null -ne $script:ui['MapCanvas']) { Update-AcMap }
}

# ----------------------------------------------------------------------------
# LLENADO DE CONTROLES
# ----------------------------------------------------------------------------

function Initialize-AcCombos {
    $ui = $script:ui
    foreach ($k in $script:AcIntervalPresets.Keys) { [void]$ui.IntervalPresetCombo.Items.Add($k) }
    [void]$ui.IntervalPresetCombo.Items.Add('Personalizado')
    [void]$ui.IntervalUnitCombo.Items.Add('s'); [void]$ui.IntervalUnitCombo.Items.Add('ms')
    foreach ($b in 'Izquierdo', 'Derecho', 'Central') { [void]$ui.ButtonCombo.Items.Add($b); [void]$ui.DefButtonCombo.Items.Add($b) }
    [void]$ui.TimingModeCombo.Items.Add('Intervalo tras clic')
    [void]$ui.TimingModeCombo.Items.Add('Cadencia fija (compensada)')
    [void]$ui.ThemeCombo.Items.Add('Oscuro'); [void]$ui.ThemeCombo.Items.Add('Claro')
    foreach ($k in $script:AcVirtualKeys.Keys) {
        [void]$ui.HotkeyStopCombo.Items.Add($k); [void]$ui.HotkeyPauseCombo.Items.Add($k); [void]$ui.HotkeyEmergencyCombo.Items.Add($k)
    }
    foreach ($l in 'Debug', 'Info', 'Warn', 'Error') { [void]$ui.LogLevelCombo.Items.Add($l) }
}

function Get-AcButtonFromIndex { param([int]$i) return @('Left', 'Right', 'Middle')[[math]::Max(0, $i)] }
function Get-AcIndexFromButton { param([string]$b) return [math]::Max(0, [array]::IndexOf(@('Left', 'Right', 'Middle'), $b)) }

function Update-AcProfileCombo {
    $script:AcLoadingUi = $true
    try {
        $ui = $script:ui
        $ui.ProfileCombo.Items.Clear()
        foreach ($p in (Get-AcProfileList)) { [void]$ui.ProfileCombo.Items.Add($p.Name) }
        $ui.ProfileCombo.SelectedItem = (Get-AcCurrentProfile).Name
        $ui.ProfilesList.Items.Clear()
        foreach ($p in (Get-AcProfileList)) {
            $suffix = if ($p.Valid) { '' } else { '  [inválido]' }
            [void]$ui.ProfilesList.Items.Add(("{0}  ({1} puntos){2}" -f $p.Name, $p.Points, $suffix))
        }
    }
    finally { $script:AcLoadingUi = $false }
}

function Get-AcSelectedProfileName {
    $item = $script:ui.ProfilesList.SelectedItem
    if ($null -eq $item) { return $null }
    $text = [string]$item
    $idx = $text.LastIndexOf('  (')
    if ($idx -gt 0) { return $text.Substring(0, $idx) }
    return $text
}

function Show-AcProfileInUi {
    <# Copia el perfil activo a los controles de la pestaña Ejecucion. #>
    $script:AcLoadingUi = $true
    try {
        $ui = $script:ui
        $p = Get-AcCurrentProfile
        $preset = Get-AcIntervalPresetName $p.IntervalMs
        $ui.IntervalPresetCombo.SelectedItem = $preset
        if ($p.IntervalMs % 1000 -eq 0 -or $p.IntervalMs -ge 1000) {
            $ui.IntervalUnitCombo.SelectedItem = 's'
            $ui.IntervalCustomBox.Text = ($p.IntervalMs / 1000.0).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
        }
        else {
            $ui.IntervalUnitCombo.SelectedItem = 'ms'
            $ui.IntervalCustomBox.Text = [string]$p.IntervalMs
        }
        $ui.ImmediateCheck.IsChecked = ($p.StartMode -eq 'Immediate')
        $ui.InitialDelayBox.Text = ($p.InitialDelayMs / 1000.0).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
        $ui.ButtonCombo.SelectedIndex = Get-AcIndexFromButton $p.Button
        $ui.DoubleClickCheck.IsChecked = [bool]$p.DoubleClick
        $ui.DoubleGapBox.Text = [string]$p.DoubleClickGapMs
        $ui.MaxCyclesBox.Text = [string]$p.MaxCycles
        $ui.MaxClicksBox.Text = [string]$p.MaxClicks
        $ui.MaxDurationBox.Text = [string][long]$p.MaxDurationSec
        $ui.CyclePauseBox.Text = [string]$p.CyclePauseMs
        $ui.TimingModeCombo.SelectedIndex = if ($p.TimingMode -eq 'FixedRate') { 1 } else { 0 }
        $ui.IntervalText.Text = Format-AcInterval $p.IntervalMs
        $ui.ValidationText.Text = ''
        Update-AcPointsGrid
        Update-AcProfileDetail
    }
    finally { $script:AcLoadingUi = $false }
}

function Read-AcProfileFromUi {
    <# Lee y valida la pestaña Ejecucion. Devuelve lista de errores; aplica si no hay. #>
    $ui = $script:ui
    $errors = New-Object System.Collections.Generic.List[string]
    $p = Get-AcCurrentProfile

    $unit = [string]$ui.IntervalUnitCombo.SelectedItem
    if (-not $unit) { $unit = 's' }
    $preset = [string]$ui.IntervalPresetCombo.SelectedItem
    if ($preset -and $preset -ne 'Personalizado') { $interval = [int]$script:AcIntervalPresets[$preset] }
    else { $interval = ConvertTo-AcIntervalMs -Text $ui.IntervalCustomBox.Text -Unit $unit }
    if ($null -eq $interval) { $errors.Add('Intervalo inválido (mínimo 10 ms; use punto o coma decimal).') }

    $delay = ConvertTo-AcIntervalMs -Text $ui.InitialDelayBox.Text -Unit 's' -MinMs 0 -MaxMs 3600000
    if ([string]::IsNullOrWhiteSpace($ui.InitialDelayBox.Text)) { $delay = 0 }
    if ($null -eq $delay) { $errors.Add('Espera inicial inválida (0 a 3600 s).') }

    $vals = @{}
    foreach ($pair in @(@('DoubleGapBox', 0, 2000, 'Separación de doble clic'), @('MaxCyclesBox', 0, 1000000000, 'Ciclos'),
            @('MaxClicksBox', 0, 1000000000, 'Clics'), @('MaxDurationBox', 0, 604800, 'Duración'), @('CyclePauseBox', 0, 86400000, 'Pausa entre ciclos'))) {
        $txt = [string]$ui[$pair[0]].Text
        if ([string]::IsNullOrWhiteSpace($txt)) { $txt = '0' }
        $n = 0L
        if ([long]::TryParse($txt.Trim(), [ref]$n) -and $n -ge $pair[1] -and $n -le $pair[2]) { $vals[$pair[0]] = $n }
        else { $errors.Add("$($pair[3]): valor entero entre $($pair[1]) y $($pair[2]).") }
    }

    if ($errors.Count -eq 0) {
        $p.IntervalMs = [int]$interval
        $p.InitialDelayMs = [int]$delay
        $p.StartMode = if ($ui.ImmediateCheck.IsChecked) { 'Immediate' } else { 'Delayed' }
        $p.Button = Get-AcButtonFromIndex $ui.ButtonCombo.SelectedIndex
        $p.DoubleClick = [bool]$ui.DoubleClickCheck.IsChecked
        $p.DoubleClickGapMs = [int]$vals['DoubleGapBox']
        $p.MaxCycles = [long]$vals['MaxCyclesBox']
        $p.MaxClicks = [long]$vals['MaxClicksBox']
        $p.MaxDurationSec = [double]$vals['MaxDurationBox']
        $p.CyclePauseMs = [int]$vals['CyclePauseBox']
        $p.TimingMode = if ($ui.TimingModeCombo.SelectedIndex -eq 1) { 'FixedRate' } else { 'AfterClick' }
        $ui.IntervalText.Text = Format-AcInterval $p.IntervalMs
    }
    $ui.ValidationText.Text = ($errors -join [Environment]::NewLine)
    return , $errors.ToArray()
}

function Save-AcUiProfile {
    <# Guardado automatico de la pestaña Ejecucion (si AutoSave esta activo). #>
    if ($script:AcLoadingUi) { return }
    $errors = Read-AcProfileFromUi
    if ($errors.Count -eq 0 -and (Get-AcConfig).AutoSave) {
        Save-AcCurrentProfile
        $script:ui.SavedText.Text = 'Guardado automáticamente ' + (Get-Date).ToString('HH:mm:ss')
    }
}

# ----------------------------------------------------------------------------
# PUNTOS Y MAPA
# ----------------------------------------------------------------------------

function Get-AcSelectedPoint { return $script:ui.PointsGrid.SelectedItem }

function Update-AcPointsGrid {
    param([string]$SelectId)
    $ui = $script:ui
    $p = Get-AcCurrentProfile
    if (-not $SelectId) {
        $sel = Get-AcSelectedPoint
        if ($null -ne $sel) { $SelectId = $sel.Id }
    }
    $ui.PointsGrid.ItemsSource = $null
    $ui.PointsGrid.ItemsSource = $p.Points
    if ($SelectId) {
        foreach ($pt in $p.Points) { if ($pt.Id -eq $SelectId) { $ui.PointsGrid.SelectedItem = $pt.PSObject.BaseObject; $ui.PointsGrid.ScrollIntoView($pt.PSObject.BaseObject); break } }
    }
    Update-AcPointEditor
    Update-AcMap
}

function Update-AcPointEditor {
    $ui = $script:ui
    $pt = Get-AcSelectedPoint
    if ($null -eq $pt) {
        $ui.PointNameBox.Text = ''; $ui.PointXBox.Text = ''; $ui.PointYBox.Text = ''; $ui.PointDelayBox.Text = ''
        $ui.PointEnabledCheck.IsChecked = $false; $ui.PointMonitorText.Text = 'Seleccione un punto de la lista o del mapa.'
        $ui.PointActionCombo.SelectedIndex = 0; $ui.PointEndXBox.Text = ''; $ui.PointEndYBox.Text = ''; $ui.PointSwipeMsBox.Text = '' 
        return
    }
    $ui.PointNameBox.Text = $pt.Name
    $ui.PointXBox.Text = [string]$pt.X
    $ui.PointYBox.Text = [string]$pt.Y
    $ui.PointDelayBox.Text = if ($pt.DelayMs -lt 0) { '' } else { [string]$pt.DelayMs }
    $ui.PointEnabledCheck.IsChecked = $pt.Enabled
    $ui.PointActionCombo.SelectedIndex = if ($pt.IsSwipe) { 1 } else { 0 }
    $ui.PointEndXBox.Text = if ($pt.IsSwipe) { [string]$pt.EndX } else { [string]($pt.X + 200) }
    $ui.PointEndYBox.Text = if ($pt.IsSwipe) { [string]$pt.EndY } else { [string]$pt.Y }
    $ui.PointSwipeMsBox.Text = [string]$pt.SwipeMs
    $ui.PointMonitorText.Text = 'Ubicación: ' + (Get-AcMonitorLabel $pt.X $pt.Y)
}

function New-AcShape {
    param([string]$Type, [double]$X, [double]$Y, [double]$W, [double]$H, [string]$Fill, [string]$Stroke, [double]$Thickness = 1)
    $shape = if ($Type -eq 'Ellipse') { New-Object System.Windows.Shapes.Ellipse } else { New-Object System.Windows.Shapes.Rectangle }
    $shape.Width = [math]::Max(1, $W); $shape.Height = [math]::Max(1, $H)
    if ($Fill) { $shape.SetResourceReference([System.Windows.Shapes.Shape]::FillProperty, $Fill) }
    if ($Stroke) { $shape.SetResourceReference([System.Windows.Shapes.Shape]::StrokeProperty, $Stroke) }
    $shape.StrokeThickness = $Thickness
    [System.Windows.Controls.Canvas]::SetLeft($shape, $X)
    [System.Windows.Controls.Canvas]::SetTop($shape, $Y)
    return $shape
}

function New-AcLabel {
    param([string]$Text, [double]$X, [double]$Y, [string]$Brush = 'MutedBrush', [double]$Size = 11)
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = $Size
    $t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
    [System.Windows.Controls.Canvas]::SetLeft($t, $X)
    [System.Windows.Controls.Canvas]::SetTop($t, $Y)
    return $t
}

function Update-AcMap {
    $c = $script:ui['MapCanvas']
    if ($null -eq $c) { return }
    $c.Children.Clear()
    $script:AcCursorMarker = $null
    $layout = Get-AcMapLayout -Width $c.ActualWidth -Height $c.ActualHeight
    if ($null -eq $layout) { return }
    $script:AcMapLayout = $layout
    foreach ($m in $layout.Monitors) {
        $fill = if ($m.Monitor.Primary) { 'CardBrush' } else { 'InputBrush' }
        [void]$c.Children.Add((New-AcShape -Type Rect -X $m.X -Y $m.Y -W $m.W -H $m.H -Fill $fill -Stroke 'LineBrush' -Thickness 1.5))
        $label = "{0}{1}  {2}x{3}  {4}%  ({5},{6})" -f $m.Monitor.Index, $(if ($m.Monitor.Primary) { ' principal' } else { '' }), $m.Monitor.Width, $m.Monitor.Height, $m.Monitor.ScalePercent, $m.Monitor.Left, $m.Monitor.Top
        [void]$c.Children.Add((New-AcLabel -Text $label -X ($m.X + 4) -Y ($m.Y + 2)))
    }
    $sel = Get-AcSelectedPoint
    foreach ($pt in (Get-AcCurrentProfile).Points) {
        $mp = ConvertTo-AcMapPoint $layout $pt.X $pt.Y
        $isSel = ($null -ne $sel -and $sel.Id -eq $pt.Id)
        $size = if ($isSel) { 14 } else { 10 }
        $fill = if (-not $pt.Enabled) { 'IdleBrush' } elseif ($isSel) { 'AccentBrush' } else { 'OkBrush' }
        [void]$c.Children.Add((New-AcShape -Type Ellipse -X ($mp.X - $size / 2) -Y ($mp.Y - $size / 2) -W $size -H $size -Fill $fill -Stroke 'FgBrush' -Thickness 1))
        [void]$c.Children.Add((New-AcLabel -Text ([string]$pt.Order) -X ($mp.X + 7) -Y ($mp.Y - 8) -Brush 'FgBrush'))
    }
    $script:AcCursorMarker = New-AcShape -Type Ellipse -X 0 -Y 0 -W 6 -H 6 -Fill 'WarnBrush' -Stroke $null -Thickness 0
    [void]$c.Children.Add($script:AcCursorMarker)
    $vd = $layout.Desktop
    $script:ui.MapInfoText.Text = "X {0}..{1} · Y {2}..{3} · {4} monitor(es)" -f $vd.Left, $vd.Right, $vd.Top, $vd.Bottom, @($layout.Monitors).Count
}

function Update-AcCursorMarker {
    param($Pos)
    if ($null -eq $script:AcCursorMarker -or $null -eq $script:AcMapLayout) { return }
    $mp = ConvertTo-AcMapPoint $script:AcMapLayout $Pos.X $Pos.Y
    [System.Windows.Controls.Canvas]::SetLeft($script:AcCursorMarker, $mp.X - 3)
    [System.Windows.Controls.Canvas]::SetTop($script:AcCursorMarker, $mp.Y - 3)
}

function Add-AcPointFromUi {
    <# Agrega un clic, o un arrastre si se indican EndX y EndY. #>
    param([int]$X, [int]$Y, [string]$Name, [Nullable[int]]$EndX, [Nullable[int]]$EndY)
    $p = Get-AcCurrentProfile
    if (-not $Name) { $Name = Get-AcNextPointName $p.Points }
    if ($null -ne $EndX -and $null -ne $EndY) { $pt = New-AcPoint -Name $Name -X $X -Y $Y -Action Swipe -EndX ([int]$EndX) -EndY ([int]$EndY) -SwipeMs 300 }
    else { $pt = New-AcPoint -Name $Name -X $X -Y $Y }
    Add-AcPoint $p $pt
    Save-AcCurrentProfile
    Update-AcPointsGrid -SelectId $pt.Id
    Update-AcProfileCombo
}

function Remove-AcPointsFromUi {
    <# Current: punto del editor; Selected: todos los seleccionados en la lista; All: todos los del perfil. #>
    param([ValidateSet('Current', 'Selected', 'All')][string]$Which)
    $p = Get-AcCurrentProfile
    switch ($Which) {
        'Current' { $pt = Get-AcSelectedPoint; if ($null -eq $pt) { throw 'Seleccione un punto.' }; $sel = @($pt) }
        'Selected' { $sel = @($script:ui.PointsGrid.SelectedItems); if ($sel.Count -eq 0) { throw 'Seleccione uno o más puntos (Ctrl o Mayús + clic).' } }
        'All' { $sel = @($p.Points); if ($sel.Count -eq 0) { return } }
    }
    $msg = if ($Which -eq 'All') { "¿Eliminar TODOS los puntos ($($sel.Count)) del perfil?" } else { "¿Eliminar $($sel.Count) punto(s): " + (($sel | ForEach-Object { $_.Name }) -join ', ') + '?' }
    if (Show-AcConfirm $msg) {
        [void](Remove-AcPoints -ProfileObject $p -Ids @($sel | ForEach-Object { $_.Id }))
        Save-AcCurrentProfile; Update-AcPointsGrid; Update-AcProfileCombo
    }
}

function Add-AcManualPoint {
    <# Pide coordenadas: X,Y para un clic; X1,Y1,X2,Y2 para un arrastre. #>
    param([switch]$Swipe)
    $vd = Get-AcVirtualDesktop
    $range = 'escritorio virtual X {0}..{1}, Y {2}..{3}' -f $vd.Left, $vd.Right, $vd.Top, $vd.Bottom
    if ($Swipe) {
        $txt = Show-AcInput -Prompt "Arrastre X1,Y1,X2,Y2 ($range). Ejemplo: 100,500,900,500" -Title 'Agregar arrastre manual'
        if ($null -eq $txt) { return }
        $n = @([regex]::Matches($txt, '-?\d+') | ForEach-Object { [int]$_.Value })
        if ($n.Count -ne 4) { throw 'Formato esperado: X1,Y1,X2,Y2 (cuatro números enteros).' }
        Add-AcPointFromUi -X $n[0] -Y $n[1] -EndX $n[2] -EndY $n[3]
    }
    else {
        $txt = Show-AcInput -Prompt "Coordenadas X,Y ($range). Ejemplo: -1280,300" -Title 'Agregar punto manual'
        if ($null -eq $txt) { return }
        if ($txt -notmatch '^\s*(-?\d+)\s*[,;\s]\s*(-?\d+)\s*$') { throw 'Formato esperado: X,Y (números enteros).' }
        Add-AcPointFromUi -X ([int]$Matches[1]) -Y ([int]$Matches[2])
    }
}

function Start-AcCapture {
    <#
    Captura asincrona: minimiza, espera clic izquierdo o F9, ESC cancela.
    Swipe: arrastre real (pulsar en el inicio, soltar en el fin) o dos pulsaciones (inicio y fin; F9 no hace clic).
    #>
    param([ValidateSet('Click', 'Swipe', 'Macro', 'Delay')][string]$Kind = 'Click')
    $script:AcCapture = @{ Kind = $Kind; Stage = 'Release'; Started = [DateTime]::UtcNow; Pos = $null; Start = $null }
    if ($Kind -eq 'Macro') { $script:AcCapture.Rec = New-AcMacroRecorder }
    if ($Kind -ne 'Delay') {
        $script:AcWindow.WindowState = 'Minimized'
        $msg = if ($Kind -eq 'Macro') { 'Captura de macro: haga clics y arrastres en secuencia (F9 = posición sin clic). ESC termina y guarda.' }
        elseif ($Kind -eq 'Swipe') { 'Captura de arrastre: arrastre del inicio al fin, o pulse clic/F9 en el inicio y luego en el fin. ESC cancela.' } else { 'Captura: haga clic en la posición o pulse F9. ESC cancela.' }
        Write-AcLog -Level Info -Message $msg
    }
    else {
        $script:ui.StatusText.Text = 'Coloque el cursor: se tomará la posición en 3 segundos...'
    }
    $script:AcCaptureTimer.Start()
}

function Step-AcCapture {
    $cap = $script:AcCapture
    if ($null -eq $cap) { $script:AcCaptureTimer.Stop(); return }
    $elapsed = ([DateTime]::UtcNow - $cap.Started).TotalSeconds
    $finish = {
        param($pos, $end)
        $script:AcCaptureTimer.Stop()
        $script:AcCapture = $null
        $script:AcWindow.WindowState = 'Normal'
        [void]$script:AcWindow.Activate()
        if ($null -ne $pos) {
            if (-not (Test-AcCoordinate $pos.X $pos.Y) -or ($null -ne $end -and -not (Test-AcCoordinate $end.X $end.Y))) {
                [void][System.Windows.MessageBox]::Show('La posición está fuera de los monitores.', 'Captura')
            }
            elseif ($null -ne $end) { Invoke-AcUi { Add-AcPointFromUi -X $pos.X -Y $pos.Y -EndX $end.X -EndY $end.Y } }
            else { Invoke-AcUi { Add-AcPointFromUi -X $pos.X -Y $pos.Y } }
            else { [void][System.Windows.MessageBox]::Show('La posición está fuera de los monitores.', 'Captura') }
        }
        else { Write-AcLog -Level Info -Message 'Captura cancelada.' }
    }
    if ($cap.Kind -eq 'Macro') {
        if (Step-AcMacroRecorder $cap.Rec) {
            $script:AcCaptureTimer.Stop(); $script:AcCapture = $null
            $script:AcWindow.WindowState = 'Normal'; [void]$script:AcWindow.Activate()
            Invoke-AcUi {
                $pts = ConvertFrom-AcMacroEvents -Events $cap.Rec.Events.ToArray()
                if ($pts.Count -eq 0) { Write-AcLog -Level Info -Message 'Macro sin acciones.'; return }
                $p = Get-AcCurrentProfile
                foreach ($q in $pts) { $q.Name = Get-AcNextPointName $p.Points; Add-AcPoint $p $q }
                Save-AcCurrentProfile
                Update-AcPointsGrid -SelectId $pts[-1].Id; Update-AcProfileCombo
                Write-AcLog -Level Info -Message ('Macro guardada: {0} acciones.' -f $pts.Count)
            }
        }
        return
    }
    if ($cap.Kind -eq 'Delay') {
        if ($elapsed -ge 3) { & $finish (Get-AcCursorPosition) $null }
        return
    }
    if ($elapsed -gt 60 -or [ACv3.Keyboard]::IsDown(0x1B)) { & $finish $null $null; return }
    $down = [ACv3.Keyboard]::IsDown(0x01) -or [ACv3.Keyboard]::IsDown(0x78)
    switch ($cap.Stage) {
        'Release' { if (-not $down -and $elapsed -gt 0.3) { $cap.Stage = 'Armed' } }
        'Armed' { if ($down) { $cap.Pos = Get-AcCursorPosition; $cap.Stage = 'Up' } }
        'Up' {
            if (-not $down) {
                if ($cap.Kind -ne 'Swipe') { & $finish $cap.Pos $null; return }
                $up = Get-AcCursorPosition
                if ($null -eq $cap.Start -and ([Math]::Abs($up.X - $cap.Pos.X) -gt 10 -or [Math]::Abs($up.Y - $cap.Pos.Y) -gt 10)) { & $finish $cap.Pos $up; return }  # arrastre real
                if ($null -eq $cap.Start) {
                    $cap.Start = $cap.Pos; $cap.Stage = 'Release'; $cap.Started = [DateTime]::UtcNow
                    Write-AcLog -Level Info -Message ('Inicio del arrastre: ({0},{1}). Ahora pulse clic o F9 en el fin.' -f $cap.Pos.X, $cap.Pos.Y)
                }
                else { & $finish $cap.Start $cap.Pos }
            }
        }
    }
}

# ----------------------------------------------------------------------------
# PERFILES Y CONFIGURACION
# ----------------------------------------------------------------------------

function Update-AcProfileDetail {
    $name = Get-AcSelectedProfileName
    if (-not $name) { $name = (Get-AcCurrentProfile).Name }
    try {
        $p = Get-AcProfile $name
        $active = @($p.Points | Where-Object { $_.Enabled }).Count
        $script:ui.ProfileDetailText.Text = ("{0}`nIntervalo: {1} · Espera: {2}`nBotón: {3} · {4}`nPuntos: {5} activos de {6}`nCiclos: {7} · Duración: {8}`nModificado (UTC): {9}" -f `
                $p.Name, (Format-AcInterval $p.IntervalMs), (Format-AcInterval $p.InitialDelayMs), $script:AcButtonNames[$p.Button],
            $(if ($p.DoubleClick) { 'doble clic' } else { 'clic sencillo' }), $active, $p.Points.Count,
            $(if ($p.MaxCycles -gt 0) { $p.MaxCycles } else { 'sin límite' }), $(if ($p.MaxDurationSec -gt 0) { Format-AcDuration $p.MaxDurationSec } else { 'sin límite' }), $p.ModifiedUtc)
    }
    catch { $script:ui.ProfileDetailText.Text = "No se pudo leer el perfil: $($_.Exception.Message)" }
}

function Show-AcSettingsInUi {
    $script:AcLoadingUi = $true
    try {
        $ui = $script:ui
        $cfg = Get-AcConfig
        $ui.ThemeCombo.SelectedIndex = if ($cfg.Theme -eq 'Light') { 1 } else { 0 }
        $ui.HotkeyStopCombo.SelectedItem = $cfg.Hotkeys.Stop
        $ui.HotkeyPauseCombo.SelectedItem = $cfg.Hotkeys.Pause
        $ui.HotkeyEmergencyCombo.SelectedItem = $cfg.Hotkeys.Emergency
        $ui.DefIntervalBox.Text = ($cfg.Defaults.IntervalMs / 1000.0).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
        $ui.DefDelayBox.Text = ($cfg.Defaults.InitialDelayMs / 1000.0).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
        $ui.DefButtonCombo.SelectedIndex = Get-AcIndexFromButton $cfg.Defaults.Button
        $ui.DefGapBox.Text = [string]$cfg.Defaults.DoubleClickGapMs
        $ui.DefDoubleCheck.IsChecked = [bool]$cfg.Defaults.DoubleClick
        $ui.SafetyMaxBox.Text = [string]$cfg.SafetyMaxCycles
        $ui.ConfirmInfiniteCheck.IsChecked = [bool]$cfg.ConfirmInfinite
        $ui.MinimizeToTrayCheck.IsChecked = [bool]$cfg.MinimizeToTray
        $ui.VerifyPositionCheck.IsChecked = [bool]$cfg.VerifyPosition
        $ui.VerifyIntegrityCheck.IsChecked = [bool]$cfg.VerifyIntegrityOnStart
        $ui.LogLevelCombo.SelectedItem = $cfg.LogLevel
        $ui.ProfilesDirBox.Text = $cfg.ProfilesDir
        $ui.LogsDirBox.Text = $cfg.LogsDir
        $ui.HotkeysText.Text = "{0} detener · {1} pausar/reanudar · {2} emergencia (funcionan aunque la ventana no tenga el foco)" -f $cfg.Hotkeys.Stop, $cfg.Hotkeys.Pause, $cfg.Hotkeys.Emergency
        $ui.PauseButton.Content = "❚❚  Pausar ($($cfg.Hotkeys.Pause))"
        $ui.StopButton.Content = "■  Detener ($($cfg.Hotkeys.Stop))"
        Update-AcStatsSummary
    }
    finally { $script:AcLoadingUi = $false }
}

function Save-AcSettingsFromUi {
    $ui = $script:ui
    $cfg = Get-AcConfig
    $errors = New-Object System.Collections.Generic.List[string]
    $iv = ConvertTo-AcIntervalMs -Text $ui.DefIntervalBox.Text -Unit 's'
    if ($null -eq $iv) { $errors.Add('Intervalo predeterminado inválido.') }
    $dl = ConvertTo-AcIntervalMs -Text $ui.DefDelayBox.Text -Unit 's' -MinMs 0 -MaxMs 3600000
    if ($null -eq $dl) { $errors.Add('Espera predeterminada inválida.') }
    $gap = 0; if (-not ([int]::TryParse($ui.DefGapBox.Text, [ref]$gap) -and $gap -ge 0 -and $gap -le 2000)) { $errors.Add('Separación de doble clic: 0 a 2000 ms.') }
    $safety = 0L; if (-not ([long]::TryParse($ui.SafetyMaxBox.Text, [ref]$safety) -and $safety -ge 1)) { $errors.Add('Tope de ciclos: entero mayor que 0.') }
    $keys = @([string]$ui.HotkeyStopCombo.SelectedItem, [string]$ui.HotkeyPauseCombo.SelectedItem, [string]$ui.HotkeyEmergencyCombo.SelectedItem)
    if (@($keys | Select-Object -Unique).Count -lt 3 -or ($keys -contains '')) { $errors.Add('Las tres teclas de acceso rápido deben ser distintas.') }
    foreach ($d in @($ui.ProfilesDirBox.Text, $ui.LogsDirBox.Text)) {
        if ([string]::IsNullOrWhiteSpace($d) -or $d.IndexOfAny([System.IO.Path]::GetInvalidPathChars()) -ge 0) { $errors.Add("Carpeta inválida: '$d'.") }
    }
    if ($errors.Count -gt 0) { $ui.SettingsStatusText.Text = ($errors -join ' '); return $false }

    $cfg.Theme = if ($ui.ThemeCombo.SelectedIndex -eq 1) { 'Light' } else { 'Dark' }
    $cfg.Hotkeys.Stop = $keys[0]; $cfg.Hotkeys.Pause = $keys[1]; $cfg.Hotkeys.Emergency = $keys[2]
    $cfg.Defaults.IntervalMs = [int]$iv
    $cfg.Defaults.InitialDelayMs = [int]$dl
    $cfg.Defaults.Button = Get-AcButtonFromIndex $ui.DefButtonCombo.SelectedIndex
    $cfg.Defaults.DoubleClickGapMs = $gap
    $cfg.Defaults.DoubleClick = [bool]$ui.DefDoubleCheck.IsChecked
    $cfg.SafetyMaxCycles = $safety
    $cfg.ConfirmInfinite = [bool]$ui.ConfirmInfiniteCheck.IsChecked
    $cfg.MinimizeToTray = [bool]$ui.MinimizeToTrayCheck.IsChecked
    $cfg.VerifyPosition = [bool]$ui.VerifyPositionCheck.IsChecked
    $cfg.VerifyIntegrityOnStart = [bool]$ui.VerifyIntegrityCheck.IsChecked
    if ($ui.LogLevelCombo.SelectedItem) { $cfg.LogLevel = [string]$ui.LogLevelCombo.SelectedItem }
    $dirsChanged = ($cfg.ProfilesDir -ne $ui.ProfilesDirBox.Text.Trim() -or $cfg.LogsDir -ne $ui.LogsDirBox.Text.Trim())
    $cfg.ProfilesDir = $ui.ProfilesDirBox.Text.Trim()
    $cfg.LogsDir = $ui.LogsDirBox.Text.Trim()
    Save-AcConfig | Out-Null
    if ($dirsChanged) {
        Update-AcDataPaths
        Initialize-AcProfiles | Out-Null
        Update-AcProfileCombo
        Show-AcProfileInUi
    }
    Set-AcTheme $cfg.Theme
    Show-AcSettingsInUi
    $ui.SettingsStatusText.Text = 'Configuración guardada ' + (Get-Date).ToString('HH:mm:ss')
    return $true
}

function Update-AcStatsSummary {
    $s = Get-AcStatisticsSummary
    $script:ui.StatsSummaryText.Text = "Sesiones: {0} · Ciclos: {1} · Clics: {2} · Tiempo activo: {3}" -f $s.Sessions, $s.TotalCycles, $s.TotalClicks, $s.TotalTime
    $int = Test-AcIntegrity
    $script:ui.SystemInfoText.Text = "PowerShell {0} ({1}) · DPI: {2} · Administrador: {3} · Integridad: {4} ({5} archivos) · Firma: {6} · Sin conexiones de red." -f `
        $PSVersionTable.PSVersion, $(if ([Environment]::Is64BitProcess) { 'x64' } else { 'x86' }), [ACv3.Dpi]::Mode, (Test-AcIsAdmin), $int.Status, $int.Checked, (Get-AcSignatureStatus)
}

# ----------------------------------------------------------------------------
# EJECUCION
# ----------------------------------------------------------------------------

function Set-AcEditingEnabled {
    param([bool]$Enabled)
    $ui = $script:ui
    foreach ($n in 'ExecutionPanel', 'ProfileCombo', 'SimulateButton', 'StartButton', 'CaptureButton', 'AddCurrentButton', 'AddManualButton',
        'DuplicatePointButton', 'TogglePointButton', 'MoveUpButton', 'MoveDownButton', 'TestPointButton', 'DeletePointButton', 'ApplyPointButton',
        'ActivateProfileButton', 'NewProfileButton', 'RenameProfileButton', 'DuplicateProfileButton', 'DeleteProfileButton', 'ImportProfileButton',
        'SaveSettingsButton', 'ResetSettingsButton') {
        if ($ui.ContainsKey($n)) { $ui[$n].IsEnabled = $Enabled }
    }
    $ui.PauseButton.IsEnabled = -not $Enabled
    $ui.StopButton.IsEnabled = $true   # siempre accesible
}

function Start-AcGuiRun {
    param([switch]$DryRun)
    $errors = Read-AcProfileFromUi
    if ($errors.Count -gt 0) { throw ($errors -join ' ') }
    Save-AcCurrentProfile
    $plan = New-AcEnginePlan -ProfileObject (Get-AcCurrentProfile) -DryRun:$DryRun
    $planErrors = @(Get-AcPlanErrors $plan)
    if ($planErrors.Count -gt 0) { throw ($planErrors -join [Environment]::NewLine) }
    $cfg = Get-AcConfig
    if ((Test-AcPlanIsInfinite $plan) -and $cfg.ConfirmInfinite) {
        if (-not (Show-AcConfirm ("Ejecución continua sin límite de ciclos, clics ni duración.`n`nTope de seguridad: {0} ciclos.`nPuede detenerla con {1} o {2}.`n`n¿Continuar?" -f $cfg.SafetyMaxCycles, $cfg.Hotkeys.Stop, $cfg.Hotkeys.Emergency) 'Ejecución infinita')) { return }
    }
    [void](Start-AcAutomation -Plan $plan -Mode 'GUI')
    $script:AcWasBusy = $true
    Set-AcEditingEnabled $false
    $script:ui.EndReasonText.Text = if ($DryRun) { 'Simulación: el cursor se mueve, sin clics.' } else { '' }
    if ($cfg.MinimizeToTray) { Hide-AcToTray }
}

function Initialize-AcTray {
    <# Icono en el área de notificación con menú: mostrar, pausar/reanudar, detener y parada de emergencia. #>
    if ($script:AcTray) { return }
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $t = New-Object System.Windows.Forms.NotifyIcon
    $t.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon((Get-Process -Id $PID).Path)
    $t.Text = 'AutoClicker Secure'
    $hk = (Get-AcConfig).Hotkeys
    $m = New-Object System.Windows.Forms.ContextMenuStrip
    [void]$m.Items.Add('Mostrar ventana', $null, { Restore-AcFromTray })
    [void]$m.Items.Add("Pausar / reanudar ($($hk.Pause))", $null, { Invoke-AcUi { Switch-AcAutomationPause } })
    [void]$m.Items.Add("Detener ($($hk.Stop))", $null, { Invoke-AcUi { Stop-AcAutomation -Reason 'Detenido desde la bandeja' } })
    [void]$m.Items.Add("Parada de emergencia ($($hk.Emergency))", $null, { Invoke-AcUi { Stop-AcAutomation -Reason 'Emergencia desde la bandeja' -Emergency } })
    $t.ContextMenuStrip = $m
    $t.Add_DoubleClick({ Restore-AcFromTray })
    $script:AcTray = $t
}

function Hide-AcToTray {
    Initialize-AcTray
    $script:AcTray.Visible = $true
    $script:AcWindow.Hide()
    $hk = (Get-AcConfig).Hotkeys
    $script:AcTray.ShowBalloonTip(3000, 'AutoClicker Secure', "Ejecutando en segundo plano. $($hk.Stop) detiene, $($hk.Pause) pausa. Doble clic en el icono para mostrar la ventana.", [System.Windows.Forms.ToolTipIcon]::Info)
}

function Restore-AcFromTray {
    if ($script:AcTray) { $script:AcTray.Visible = $false }
    $script:AcWindow.Show()
    $script:AcWindow.WindowState = 'Normal'
    [void]$script:AcWindow.Activate()
}

function Update-AcStatusView {
    $ui = $script:ui
    Receive-AcEngineEvents
    $s = Get-AcEngineSnapshot
    $brush = switch ($s.State) {
        'Running' { 'OkBrush' } 'Waiting' { 'AccentBrush' } 'Paused' { 'WarnBrush' } 'Error' { 'ErrBrush' } default { 'IdleBrush' }
    }
    $ui.StatusDot.SetResourceReference([System.Windows.Shapes.Shape]::FillProperty, $brush)
    if ($s.IsBusy) {
        $ui.EngineStateText.Text = $s.StateText
        $ui.StatusText.Text = "MOTOR ACTIVO · $($s.StateText) · perfil $((Get-AcCurrentProfile).Name)"
        $ui.CyclesText.Text = [string]$s.Cycles
        $ui.ClicksText.Text = [string]$s.Clicks
        $ui.ElapsedText.Text = $s.Elapsed
        $ui.RemainingText.Text = $s.Remaining
        $ui.CurrentPointText.Text = if ($s.CurrentPoint) { $s.CurrentPoint } else { '-' }
        $ui.NextText.Text = ('{0:N2} s ({1})' -f ($s.RemainingMs / 1000.0), $s.Phase)
        $ui.NextProgress.Value = if ($s.PhaseTotalMs -gt 0) { 100.0 * (1 - $s.RemainingMs / $s.PhaseTotalMs) } else { 0 }
        if ($script:AcTray -and $script:AcTray.Visible) {
            $tip = 'AutoClicker · {0} · ciclos {1} · clics {2}' -f $s.StateText, $s.Cycles, $s.Clicks
            $script:AcTray.Text = $tip.Substring(0, [Math]::Min(63, $tip.Length))
        }
        $ui.PauseButton.Content = if ($s.IsPaused) { "▶  Reanudar ($((Get-AcConfig).Hotkeys.Pause))" } else { "❚❚  Pausar ($((Get-AcConfig).Hotkeys.Pause))" }
    }
    elseif ($script:AcWasBusy) {
        $script:AcWasBusy = $false
        if ($script:AcTray -and $script:AcTray.Visible) { Restore-AcFromTray }
        [void](Complete-AcSession)
        Set-AcEditingEnabled $true
        $ui.EngineStateText.Text = $s.StateText
        $ui.EndReasonText.Text = $s.EndReason
        $ui.StatusText.Text = "Inactivo · última sesión: $($s.EndReason)"
        $ui.CyclesText.Text = [string]$s.Cycles
        $ui.ClicksText.Text = [string]$s.Clicks
        $ui.ElapsedText.Text = $s.Elapsed
        $ui.RemainingText.Text = '-'
        $ui.NextText.Text = '-'
        $ui.NextProgress.Value = 0
        Show-AcSettingsInUi
        if ($s.State -eq 'Error') { [void][System.Windows.MessageBox]::Show("La automatización terminó con error:`n$($s.LastError)", 'AutoClicker', 'OK', 'Error') }
    }

    # Cursor en vivo
    try {
        $pos = Get-AcCursorPosition
        $ui.CursorText.Text = "Cursor: X {0}  Y {1}  · {2}" -f $pos.X, $pos.Y, (Get-AcMonitorLabel $pos.X $pos.Y)
        Update-AcCursorMarker $pos
    }
    catch { Write-Verbose 'cursor' }

    # Registro
    $lines = Get-AcLogLines -Last 400
    if ($script:AcLogBuffer.Count -ne $script:AcLogShown) {
        $script:AcLogShown = $script:AcLogBuffer.Count
        $ui.LogBox.Text = ($lines -join [Environment]::NewLine)
        $ui.LogBox.ScrollToEnd()
    }
}

# ----------------------------------------------------------------------------
# EVENTOS
# ----------------------------------------------------------------------------

function Register-AcGuiEvents {
    $ui = $script:ui

    # --- Control ---
    $ui.StartButton.Add_Click({ Invoke-AcUi { Start-AcGuiRun } })
    $ui.SimulateButton.Add_Click({ Invoke-AcUi { Start-AcGuiRun -DryRun } })
    $ui.PauseButton.Add_Click({ Invoke-AcUi { Switch-AcAutomationPause } })
    $ui.StopButton.Add_Click({ Invoke-AcUi { Stop-AcAutomation -Reason 'Detenido desde la ventana' } })
    $ui.ThemeButton.Add_Click({
            Invoke-AcUi {
                $cfg = Get-AcConfig
                $cfg.Theme = if ($cfg.Theme -eq 'Dark') { 'Light' } else { 'Dark' }
                Save-AcConfig | Out-Null
                Set-AcTheme $cfg.Theme
                Show-AcSettingsInUi
            }
        })

    $ui.ProfileCombo.Add_SelectionChanged({
            if ($script:AcLoadingUi) { return }
            Invoke-AcUi {
                $name = [string]$script:ui.ProfileCombo.SelectedItem
                if ($name -and $name -ne (Get-AcCurrentProfile).Name) { Select-AcProfile $name | Out-Null; Show-AcProfileInUi; Update-AcProfileCombo }
            }
        })

    # --- Ejecucion (guardado automatico) ---
    foreach ($n in 'IntervalCustomBox', 'InitialDelayBox', 'DoubleGapBox', 'MaxCyclesBox', 'MaxClicksBox', 'MaxDurationBox', 'CyclePauseBox') {
        $ui[$n].Add_LostFocus({ Invoke-AcUi { Save-AcUiProfile } })
    }
    $ui.IntervalCustomBox.Add_TextChanged({
            if ($script:AcLoadingUi) { return }
            $script:AcLoadingUi = $true
            try { $script:ui.IntervalPresetCombo.SelectedItem = 'Personalizado' } finally { $script:AcLoadingUi = $false }
        })
    # Al elegir un intervalo predefinido se muestra su valor en el cuadro personalizado.
    $ui.IntervalPresetCombo.Add_SelectionChanged({
            if ($script:AcLoadingUi) { return }
            $sel = [string]$script:ui.IntervalPresetCombo.SelectedItem
            if ($sel -and $sel -ne 'Personalizado') {
                $script:AcLoadingUi = $true
                try {
                    $ms = [int]$script:AcIntervalPresets[$sel]
                    if ($ms -ge 1000) { $script:ui.IntervalUnitCombo.SelectedItem = 's'; $script:ui.IntervalCustomBox.Text = ($ms / 1000.0).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture) }
                    else { $script:ui.IntervalUnitCombo.SelectedItem = 'ms'; $script:ui.IntervalCustomBox.Text = [string]$ms }
                }
                finally { $script:AcLoadingUi = $false }
            }
        })
    foreach ($n in 'IntervalPresetCombo', 'IntervalUnitCombo', 'ButtonCombo', 'TimingModeCombo') {
        $ui[$n].Add_SelectionChanged({ Invoke-AcUi { Save-AcUiProfile } })
    }
    foreach ($n in 'ImmediateCheck', 'DoubleClickCheck') {
        $ui[$n].Add_Checked({ Invoke-AcUi { Save-AcUiProfile } })
        $ui[$n].Add_Unchecked({ Invoke-AcUi { Save-AcUiProfile } })
    }

    # --- Puntos ---
    $ui.PointsGrid.Add_SelectionChanged({ Update-AcPointEditor; Update-AcMap })
    # Menús desplegables: Capturar y Agregar manual ofrecen Clic o Arrastre
    $newMenu = {
        param($btn, [object[]]$items)
        $cm = New-Object System.Windows.Controls.ContextMenu
        foreach ($it in $items) { $mi = New-Object System.Windows.Controls.MenuItem; $mi.Header = $it[0]; $mi.Add_Click($it[1]); [void]$cm.Items.Add($mi) }
        $btn.ContextMenu = $cm
        $btn.Add_Click({ param($s, $e) $s.ContextMenu.PlacementTarget = $s; $s.ContextMenu.Placement = 'Bottom'; $s.ContextMenu.IsOpen = $true })
    }
    & $newMenu $ui.CaptureButton @(
        , @('Capturar clic (clic o F9)', { Invoke-AcUi { Start-AcCapture -Kind Click } })
        , @('Capturar arrastre (inicio y fin)', { Invoke-AcUi { Start-AcCapture -Kind Swipe } })
        , @('Capturar macro (secuencia con tiempos; ESC termina)', { Invoke-AcUi { Start-AcCapture -Kind Macro } }))
    & $newMenu $ui.DeletePointButton @(
        , @('Eliminar punto actual', { Invoke-AcUi { Remove-AcPointsFromUi -Which Current } })
        , @('Eliminar puntos seleccionados', { Invoke-AcUi { Remove-AcPointsFromUi -Which Selected } })
        , @('Eliminar todos los puntos', { Invoke-AcUi { Remove-AcPointsFromUi -Which All } }))
    & $newMenu $ui.AddManualButton @(
        , @('Clic: X,Y', { Invoke-AcUi { Add-AcManualPoint -Swipe:$false } })
        , @('Arrastre: X1,Y1 → X2,Y2', { Invoke-AcUi { Add-AcManualPoint -Swipe:$true } }))
    $ui.AddCurrentButton.Add_Click({ Invoke-AcUi { Start-AcCapture -Kind Delay } })
    $ui.ApplyPointButton.Add_Click({
            Invoke-AcUi {
                $pt = Get-AcSelectedPoint
                if ($null -eq $pt) { throw 'Seleccione un punto.' }
                $x = 0; $y = 0
                if (-not [int]::TryParse($script:ui.PointXBox.Text, [ref]$x) -or -not [int]::TryParse($script:ui.PointYBox.Text, [ref]$y)) { throw 'X e Y deben ser enteros.' }
                $delay = -1
                if (-not [string]::IsNullOrWhiteSpace($script:ui.PointDelayBox.Text)) {
                    if (-not [int]::TryParse($script:ui.PointDelayBox.Text, [ref]$delay) -or $delay -lt 0) { throw 'Retardo: entero en ms (vacío = usar intervalo del perfil).' }
                }
                $act = 'Click'; $ex = 0; $ey = 0; $ms = 300
                if ($script:ui.PointActionCombo.SelectedIndex -eq 1) {
                    $act = 'Swipe'
                    if (-not [int]::TryParse($script:ui.PointEndXBox.Text, [ref]$ex) -or -not [int]::TryParse($script:ui.PointEndYBox.Text, [ref]$ey)) { throw 'Fin X y Fin Y deben ser enteros.' }
                    if (-not [int]::TryParse($script:ui.PointSwipeMsBox.Text, [ref]$ms)) { throw 'Duración del arrastre: entero en ms (50 - 5000).' }
                }
                Set-AcPoint -ProfileObject (Get-AcCurrentProfile) -Id $pt.Id -Name $script:ui.PointNameBox.Text -X $x -Y $y -Enabled ([bool]$script:ui.PointEnabledCheck.IsChecked) -DelayMs $delay -Action $act -EndX $ex -EndY $ey -SwipeMs $ms | Out-Null
                Save-AcCurrentProfile
                Update-AcPointsGrid -SelectId $pt.Id
            }
        })
    $ui.DuplicatePointButton.Add_Click({
            Invoke-AcUi {
                $pt = Get-AcSelectedPoint; if ($null -eq $pt) { throw 'Seleccione un punto.' }
                $c = Copy-AcPoint (Get-AcCurrentProfile) $pt.Id; Save-AcCurrentProfile; Update-AcPointsGrid -SelectId $c.Id
            }
        })
    $ui.TogglePointButton.Add_Click({
            Invoke-AcUi {
                $pt = Get-AcSelectedPoint; if ($null -eq $pt) { throw 'Seleccione un punto.' }
                Set-AcPoint -ProfileObject (Get-AcCurrentProfile) -Id $pt.Id -Enabled (-not $pt.Enabled) | Out-Null
                Save-AcCurrentProfile; Update-AcPointsGrid -SelectId $pt.Id
            }
        })
    $ui.MoveUpButton.Add_Click({
            Invoke-AcUi { $pt = Get-AcSelectedPoint; if ($null -ne $pt -and (Move-AcPoint (Get-AcCurrentProfile) $pt.Id -1)) { Save-AcCurrentProfile; Update-AcPointsGrid -SelectId $pt.Id } }
        })
    $ui.MoveDownButton.Add_Click({
            Invoke-AcUi { $pt = Get-AcSelectedPoint; if ($null -ne $pt -and (Move-AcPoint (Get-AcCurrentProfile) $pt.Id 1)) { Save-AcCurrentProfile; Update-AcPointsGrid -SelectId $pt.Id } }
        })
    $ui.TestPointButton.Add_Click({
            Invoke-AcUi {
                $pt = Get-AcSelectedPoint; if ($null -eq $pt) { throw 'Seleccione un punto.' }
                $ok = Set-AcCursorPosition -X $pt.X -Y $pt.Y
                $script:ui.PointMonitorText.Text = "Cursor movido a ($($pt.X),$($pt.Y)) sin clic. Verificado: $ok"
            }
        })
    $ui.MapCanvas.Add_SizeChanged({ Update-AcMap })
    $ui.MapCanvas.Add_MouseLeftButtonDown({
            param($s, $e)
            Invoke-AcUi {
                $layout = $script:AcMapLayout
                if ($null -eq $layout) { return }
                $pos = $e.GetPosition($script:ui.MapCanvas)
                $x = [int](($pos.X - $layout.OffsetX) / $layout.Scale + $layout.Desktop.Left)
                $y = [int](($pos.Y - $layout.OffsetY) / $layout.Scale + $layout.Desktop.Top)
                $near = Find-AcNearestPoint (Get-AcCurrentProfile) $x $y
                if ($null -ne $near) {
                    $mp = ConvertTo-AcMapPoint $layout $near.X $near.Y
                    if ([math]::Sqrt([math]::Pow($mp.X - $pos.X, 2) + [math]::Pow($mp.Y - $pos.Y, 2)) -le 15) {
                        $script:ui.PointsGrid.SelectedItem = $near.PSObject.BaseObject
                        $script:ui.MainTabs.SelectedItem = $script:ui.PointsTab.PSObject.BaseObject
                    }
                }
            }
        })

    # --- Perfiles ---
    $ui.ProfilesList.Add_SelectionChanged({
            $n = Get-AcSelectedProfileName
            if ($n) { $script:ui.ProfileNameBox.Text = $n }
            Update-AcProfileDetail
        })
    $ui.ActivateProfileButton.Add_Click({
            Invoke-AcUi { $n = Get-AcSelectedProfileName; if (-not $n) { throw 'Seleccione un perfil.' }; Select-AcProfile $n | Out-Null; Update-AcProfileCombo; Show-AcProfileInUi }
        })
    $ui.NewProfileButton.Add_Click({
            Invoke-AcUi {
                $name = $script:ui.ProfileNameBox.Text.Trim()
                if (-not $name -or (Test-AcProfileExists $name)) { $name = Show-AcInput -Prompt 'Nombre del nuevo perfil:' -Default (Get-AcUniqueProfileName 'Nuevo perfil') }
                if (-not $name) { return }
                New-AcProfile -Name $name | Out-Null; Select-AcProfile $name | Out-Null; Update-AcProfileCombo; Show-AcProfileInUi
            }
        })
    $ui.RenameProfileButton.Add_Click({
            Invoke-AcUi {
                $old = Get-AcSelectedProfileName; if (-not $old) { throw 'Seleccione un perfil.' }
                $new = $script:ui.ProfileNameBox.Text.Trim()
                if (-not $new -or $new -eq $old) { $new = Show-AcInput -Prompt "Nuevo nombre para '$old':" -Default $old }
                if (-not $new -or $new -eq $old) { return }
                $wasCurrent = ((Get-AcCurrentProfile).Name -ieq $old)
                $r = Rename-AcProfile -Name $old -NewName $new
                if ($wasCurrent) { Select-AcProfile $r.Name | Out-Null }
                Update-AcProfileCombo; Show-AcProfileInUi
            }
        })
    $ui.DuplicateProfileButton.Add_Click({
            Invoke-AcUi { $n = Get-AcSelectedProfileName; if (-not $n) { throw 'Seleccione un perfil.' }; [void](Copy-AcProfile -Name $n); Update-AcProfileCombo }
        })
    $ui.DeleteProfileButton.Add_Click({
            Invoke-AcUi {
                $n = Get-AcSelectedProfileName; if (-not $n) { throw 'Seleccione un perfil.' }
                if (-not (Show-AcConfirm "¿Eliminar el perfil '$n' y su archivo JSON?")) { return }
                $wasCurrent = ((Get-AcCurrentProfile).Name -ieq $n)
                Remove-AcProfile -Name $n
                if ($wasCurrent) { Initialize-AcProfiles | Out-Null }
                Update-AcProfileCombo; Show-AcProfileInUi
            }
        })
    $ui.ExportProfileButton.Add_Click({
            Invoke-AcUi {
                $n = Get-AcSelectedProfileName; if (-not $n) { $n = (Get-AcCurrentProfile).Name }
                $dlg = New-Object Microsoft.Win32.SaveFileDialog
                $dlg.Filter = 'Perfil JSON (*.json)|*.json'; $dlg.FileName = Get-AcProfileFileName $n
                if ($dlg.ShowDialog($script:AcWindow)) { Export-AcProfile -Name $n -Path $dlg.FileName | Out-Null; $script:ui.ProfileDetailText.Text = "Exportado: $($dlg.FileName)" }
            }
        })
    $ui.ImportProfileButton.Add_Click({
            Invoke-AcUi {
                $dlg = New-Object Microsoft.Win32.OpenFileDialog
                $dlg.Filter = 'Perfil JSON (*.json)|*.json'
                if ($dlg.ShowDialog($script:AcWindow)) {
                    $r = Import-AcProfile -Path $dlg.FileName
                    Update-AcProfileCombo
                    [void][System.Windows.MessageBox]::Show("Perfil importado: $($r.Profile.Name)`nPuntos desactivados por estar fuera de los monitores: $($r.DisabledPoints)", 'Importar')
                }
            }
        })

    # --- Configuracion ---
    $ui.SaveSettingsButton.Add_Click({ Invoke-AcUi { [void](Save-AcSettingsFromUi) } })
    $ui.ResetSettingsButton.Add_Click({
            Invoke-AcUi {
                if (Show-AcConfirm '¿Restaurar la configuración general a los valores predeterminados? Los perfiles no se borran.') {
                    Reset-AcConfig | Out-Null; Set-AcTheme (Get-AcConfig).Theme; Show-AcSettingsInUi; Initialize-AcProfiles | Out-Null; Update-AcProfileCombo; Show-AcProfileInUi
                }
            }
        })
    $ui.ExportStatsButton.Add_Click({
            Invoke-AcUi {
                $dlg = New-Object Microsoft.Win32.SaveFileDialog
                $dlg.Filter = 'CSV (*.csv)|*.csv'; $dlg.FileName = 'estadisticas-{0}.csv' -f (Get-Date).ToString('yyyyMMdd-HHmm')
                if ($dlg.ShowDialog($script:AcWindow)) { Export-AcStatisticsCsv -Path $dlg.FileName | Out-Null; $script:ui.SettingsStatusText.Text = "Exportado: $($dlg.FileName)" }
            }
        })
    $ui.VerifyIntegrityButton.Add_Click({
            Invoke-AcUi {
                $r = Test-AcIntegrity
                $msg = switch ($r.Status) {
                    'Ok' { "Integridad correcta: $($r.Checked) archivos verificados con SHA-256." }
                    'NoManifest' { 'No hay manifiesto integrity.sha256 (copia de desarrollo). Genérelo con Security/integrity/New-Manifest.ps1.' }
                    default { "Archivos alterados o faltantes:`n" + ($r.Failures -join "`n") }
                }
                [void][System.Windows.MessageBox]::Show($msg, 'Integridad')
                Update-AcStatsSummary
            }
        })
    $ui.OpenProfilesButton.Add_Click({ Invoke-AcUi { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $script:AcPaths.ProfilesDir) } })
    $ui.OpenLogsButton.Add_Click({ Invoke-AcUi { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $script:AcPaths.LogsDir) } })
    $ui.ClearLogViewButton.Add_Click({ $script:AcLogBuffer.Clear(); $script:AcLogShown = -1 })

    # --- Ventana ---
    $script:AcWindow.Add_Closing({
            param($s, $e)
            $eng = Get-AcEngine
            if ($eng.IsBusy) {
                if (-not (Show-AcConfirm 'La automatización está en curso. ¿Detenerla y salir?')) { $e.Cancel = $true; return }
                Stop-AcAutomation -Reason 'Ventana cerrada'
                [void]$eng.Join(2000)
                [void](Complete-AcSession)
            }
            $script:AcUiTimer.Stop(); $script:AcCaptureTimer.Stop()
            if ($script:AcTray) { $script:AcTray.Visible = $false; $script:AcTray.Dispose(); $script:AcTray = $null }
            Clear-AcMouseButtons
            Save-AcConfig | Out-Null
            Write-AcLog -Level Info -Message 'Ventana cerrada.'
        })
}

# ----------------------------------------------------------------------------
# ARRANQUE
# ----------------------------------------------------------------------------

function New-AcMainWindow {
    <# Construye e inicializa la ventana sin mostrarla (la usan Start-AcGui y las pruebas). #>
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    $script:ui = @{}
    $script:AcWindow = (Import-AcXaml 'MainWindow.xaml').PSObject.BaseObject
    # Content es de tipo object: se asigna el elemento WPF real (no el PSObject) para que se dibuje.
    $script:ui.PointsTab.Content = (Import-AcXaml 'Coordinates.xaml').PSObject.BaseObject
    $script:ui.ProfilesTab.Content = (Import-AcXaml 'Profiles.xaml').PSObject.BaseObject
    $script:ui.SettingsTab.Content = (Import-AcXaml 'Settings.xaml').PSObject.BaseObject
    $script:AcWindow.Title = "$script:AcProduct v$script:AcVersion"

    Initialize-AcCombos
    Set-AcTheme (Get-AcConfig).Theme
    Update-AcProfileCombo
    Show-AcProfileInUi
    Show-AcSettingsInUi
    Set-AcEditingEnabled $true

    $vd = Get-AcVirtualDesktop
    $script:ui.FooterText.Text = "Escritorio virtual: {0} · DPI {1} · Carpeta: {2}" -f $vd.Summary, [ACv3.Dpi]::Mode, $script:AcPaths.Base

    $script:AcUiTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:AcUiTimer.Interval = [TimeSpan]::FromMilliseconds(100)
    $script:AcUiTimer.Add_Tick({ try { Update-AcStatusView } catch { Write-AcLog -Level Error -Message "UI: $($_.Exception.Message)" } })

    $script:AcCaptureTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:AcCaptureTimer.Interval = [TimeSpan]::FromMilliseconds(20)
    $script:AcCaptureTimer.Add_Tick({ try { Step-AcCapture } catch { Write-AcLog -Level Error -Message "Captura: $($_.Exception.Message)"; $script:AcCaptureTimer.Stop() } })

    Register-AcGuiEvents
    $script:AcUiTimer.Start()
    return $script:AcWindow
}

function Start-AcGui {
    [void](New-AcMainWindow)
    Write-AcLog -Level Info -Message 'Interfaz grafica abierta.'
    [void]$script:AcWindow.ShowDialog()
}
