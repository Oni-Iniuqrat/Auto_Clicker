<#
.SYNOPSIS
    Pruebas automaticas de AutoClicker Secure Portable v3.0 (Windows).
    Sin dependencias externas (no requiere Pester).

.DESCRIPTION
    Niveles:
      1. Estatico    : sintaxis PowerShell de todos los modulos, XAML bien formado,
                       JSON validos, codificacion (BOM si hay caracteres no ASCII).
      2. Logica      : numeros con punto/coma, intervalos, validacion de perfiles,
                       perfiles (crear/renombrar/duplicar/exportar/importar),
                       configuracion, estadisticas CSV.
      3. Motor       : compilacion C#; en Windows: escritorio virtual, simulacion
                       (sin clics) con medicion de precision temporal.
      4. Extremo a extremo (solo Windows con escritorio interactivo): crea una
                       ventana con un boton, el motor hace clic real sobre ella y
                       se verifica la cantidad de clics recibidos.

    Uso:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1 [-SkipE2E]
    Codigo de salida: numero de pruebas fallidas (0 = todo correcto).
#>
[CmdletBinding()]
param([switch]$SkipE2E)

$ErrorActionPreference = 'Stop'
$AppBase = Split-Path -Parent $PSScriptRoot
$IsWin = ($env:OS -eq 'Windows_NT')
$script:Results = New-Object System.Collections.Generic.List[object]

function Test-Case {
    param([string]$Name, [scriptblock]$Body)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $r = & $Body
        if ($r -is [string] -and $r.StartsWith('SKIP:')) {
            $script:Results.Add([pscustomobject]@{ Name = $Name; Result = 'SKIP'; Detail = $r.Substring(5).Trim(); Ms = $sw.ElapsedMilliseconds })
            Write-Host ("  [SKIP] {0} - {1}" -f $Name, $r.Substring(5).Trim()) -ForegroundColor DarkYellow
        }
        else {
            $script:Results.Add([pscustomobject]@{ Name = $Name; Result = 'PASS'; Detail = ''; Ms = $sw.ElapsedMilliseconds })
            Write-Host ("  [PASS] {0}" -f $Name) -ForegroundColor Green
        }
    }
    catch {
        $script:Results.Add([pscustomobject]@{ Name = $Name; Result = 'FAIL'; Detail = $_.Exception.Message; Ms = $sw.ElapsedMilliseconds })
        Write-Host ("  [FAIL] {0} - {1}" -f $Name, $_.Exception.Message) -ForegroundColor Red
    }
}
function Assert-True { param($Condition, [string]$Message = 'Se esperaba verdadero') if (-not $Condition) { throw $Message } }
function Assert-Equal {
    param($Expected, $Actual, [string]$Message = '')
    if ($Expected -ne $Actual) { throw ("Esperado '{0}', obtenido '{1}'. {2}" -f $Expected, $Actual, $Message) }
}
function Assert-Throws {
    param([scriptblock]$Body, [string]$Message = 'Se esperaba una excepcion')
    $threw = $false
    try { & $Body } catch { $threw = $true }
    if (-not $threw) { throw $Message }
}

Write-Host "AutoClicker Secure Portable - pruebas ($(if ($IsWin) {'Windows'} else {'no Windows: solo estaticas y logica'}), PowerShell $($PSVersionTable.PSVersion))" -ForegroundColor Cyan

# ============================================================================
# 1. ESTATICO
# ============================================================================
Write-Host "`n1. Analisis estatico" -ForegroundColor Cyan

Test-Case 'Sintaxis PowerShell de todos los .ps1' {
    $files = Get-ChildItem -Path $AppBase -Recurse -Filter *.ps1
    foreach ($f in $files) {
        $tokens = $null; $errs = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errs)
        if ($errs.Count -gt 0) { throw ("{0}: {1} (linea {2})" -f $f.Name, $errs[0].Message, $errs[0].Extent.StartLineNumber) }
    }
}

Test-Case 'Codificacion: .ps1 con caracteres no ASCII deben tener BOM UTF-8 (PS 5.1)' {
    foreach ($f in (Get-ChildItem -Path $AppBase -Recurse -Filter *.ps1)) {
        $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
        $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
        $nonAscii = $false
        foreach ($b in $bytes) { if ($b -gt 127) { $nonAscii = $true; break } }
        if ($nonAscii -and -not $hasBom) { throw "$($f.Name) contiene caracteres no ASCII sin BOM" }
    }
}

Test-Case 'XAML bien formado y sin x:Class ni eventos en linea' {
    foreach ($f in (Get-ChildItem -Path (Join-Path $AppBase 'UI') -Filter *.xaml)) {
        $text = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8
        [xml]$x = $text
        if ($text -match 'x:Class=') { throw "$($f.Name) contiene x:Class" }
        if ($text -match '\s(Click|Loaded|Checked|SelectionChanged)="') { throw "$($f.Name) contiene manejadores en linea" }
    }
}

Test-Case 'Nombres x:Name unicos entre todos los XAML' {
    $seen = @{}
    foreach ($f in (Get-ChildItem -Path (Join-Path $AppBase 'UI') -Filter *.xaml)) {
        foreach ($m in [regex]::Matches((Get-Content -LiteralPath $f.FullName -Raw), 'x:Name="([^"]+)"')) {
            $n = $m.Groups[1].Value
            if ($seen.ContainsKey($n)) { throw "x:Name duplicado: $n ($($f.Name) y $($seen[$n]))" }
            $seen[$n] = $f.Name
        }
    }
}

Test-Case 'Controles referenciados en Gui.ps1 existen en los XAML' {
    $names = @{}
    foreach ($f in (Get-ChildItem -Path (Join-Path $AppBase 'UI') -Filter *.xaml)) {
        foreach ($m in [regex]::Matches((Get-Content -LiteralPath $f.FullName -Raw), 'x:Name="([^"]+)"')) { $names[$m.Groups[1].Value] = $true }
    }
    $gui = Get-Content -LiteralPath (Join-Path (Join-Path $AppBase 'Modules') 'Gui.ps1') -Raw
    $refs = [regex]::Matches($gui, '\$(?:script:)?ui(?:\.|\[\x27)([A-Z][A-Za-z]+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
    $missing = @($refs | Where-Object { -not $names.ContainsKey($_) -and $_ -notin @('ContainsKey', 'Keys') })
    if ($missing.Count -gt 0) { throw ('No existen en XAML: ' + ($missing -join ', ')) }
}

Test-Case 'Sin funciones duplicadas entre modulos' {
    $all = @{}
    foreach ($f in (Get-ChildItem -Path (Join-Path $AppBase 'Modules') -Filter *.ps1)) {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$null)
        foreach ($fn in $ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
            if ($all.ContainsKey($fn.Name)) { throw "Funcion duplicada: $($fn.Name) en $($f.Name) y $($all[$fn.Name])" }
            $all[$fn.Name] = $f.Name
        }
    }
}

Test-Case 'Todas las funciones Ac llamadas estan definidas' {
    $defined = @{}
    $calls = @{}
    foreach ($f in (Get-ChildItem -Path $AppBase -Recurse -Filter *.ps1 | Where-Object { $_.FullName -notmatch '[\\/]tests[\\/]' })) {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$null)
        foreach ($fn in $ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { $defined[$fn.Name] = $true }
        foreach ($c in $ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.CommandAst] }, $true)) {
            $n = $c.GetCommandName()
            if ($n -and $n -match '^[A-Z][a-z]+-Ac[A-Za-z]+$') { $calls[$n] = $f.Name }
        }
    }
    $missing = @($calls.Keys | Where-Object { -not $defined.ContainsKey($_) })
    if ($missing.Count -gt 0) { throw ('Funciones no definidas: ' + ($missing -join ', ')) }
}

Test-Case 'JSON del proyecto validos' {
    $root = Split-Path -Parent $AppBase
    foreach ($f in (Get-ChildItem -Path $root -Recurse -Filter *.json -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '[\\/](\.git|node_modules|dist)[\\/]' })) {
        try { [void](Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { throw "$($f.FullName): $($_.Exception.Message)" }
    }
}

# ============================================================================
# 2. LOGICA (en una copia temporal aislada de la aplicacion)
# ============================================================================
Write-Host "`n2. Logica" -ForegroundColor Cyan

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("acv3-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmp | Out-Null
Copy-Item -Path (Join-Path $AppBase 'Modules') -Destination $tmp -Recurse
Copy-Item -Path (Join-Path $AppBase 'UI') -Destination $tmp -Recurse

foreach ($m in 'Core', 'Validation', 'Mouse', 'Coordinates', 'Profiles', 'Statistics', 'Automation', 'Cli') {
    . (Join-Path (Join-Path $tmp 'Modules') "$m.ps1")
}
Set-StrictMode -Off

Test-Case 'Compilacion del motor C# (Engine.cs)' {
    Initialize-AcPaths -Base $tmp | Out-Null
    if (-not ('ACv3.ClickEngine' -as [type])) {
        Add-Type -TypeDefinition (Get-Content -LiteralPath (Join-Path (Join-Path $tmp 'Modules') 'Engine.cs') -Raw) -Language CSharp
    }
    Assert-True ('ACv3.ClickEngine' -as [type]) 'Tipo no cargado'
}

Test-Case 'Inicializacion del entorno y perfiles de ejemplo' {
    $null = Initialize-AcEnvironment -Base $tmp -SkipIntegrity -SkipNative
    $names = @(Get-AcProfileList | ForEach-Object Name)
    foreach ($n in 'Trabajo', 'Navegacion', 'Pruebas') { Assert-True ($names -contains $n) "Falta perfil $n" }
    Assert-True (Test-Path (Join-Path $tmp 'config.json')) 'No se creo config.json'
}

Test-Case 'ConvertTo-AcNumber acepta punto y coma decimal' {
    Assert-Equal 0.25 (ConvertTo-AcNumber '0,25')
    Assert-Equal 0.25 (ConvertTo-AcNumber '0.25')
    Assert-Equal 2 (ConvertTo-AcNumber ' 2 ')
    Assert-Equal 0.5 (ConvertTo-AcNumber ',5')
    Assert-True ($null -eq (ConvertTo-AcNumber '1.000,5')) 'Separadores ambiguos'
    Assert-True ($null -eq (ConvertTo-AcNumber 'abc')) 'Texto'
    Assert-True ($null -eq (ConvertTo-AcNumber 'NaN')) 'NaN'
    Assert-True ($null -eq (ConvertTo-AcNumber '')) 'Vacio'
}

Test-Case 'ConvertTo-AcIntervalMs: unidades, sufijos y limites' {
    Assert-Equal 250 (ConvertTo-AcIntervalMs '0,25' -Unit s)
    Assert-Equal 100 (ConvertTo-AcIntervalMs '0.1' -Unit s)
    Assert-Equal 1500 (ConvertTo-AcIntervalMs '1500' -Unit ms)
    Assert-Equal 250 (ConvertTo-AcIntervalMs '250ms' -Unit s)
    Assert-Equal 2000 (ConvertTo-AcIntervalMs '2 s' -Unit ms)
    Assert-True ($null -eq (ConvertTo-AcIntervalMs '0,005' -Unit s)) 'Menor de 10 ms'
    Assert-True ($null -eq (ConvertTo-AcIntervalMs '-1' -Unit s)) 'Negativo'
    Assert-Equal 0 (ConvertTo-AcIntervalMs '0' -Unit s -MinMs 0)
}

Test-Case 'Test-AcName' {
    Assert-True (Test-AcName 'Trabajo') 'valido'
    Assert-True (Test-AcName 'Navegación 2') 'acentos'
    Assert-True (-not (Test-AcName '')) 'vacio'
    Assert-True (-not (Test-AcName 'a/b')) 'barra'
    Assert-True (-not (Test-AcName ('x' * 61))) 'largo'
    Assert-True (-not (Test-AcName '..')) 'puntos'
}

Test-Case 'Validacion de perfiles: rechaza datos invalidos' {
    $bad = '{"SchemaVersion":3,"Name":"x","IntervalMs":5,"Button":"Izq","DoubleClick":"si","Points":[{"Name":"","X":"a","Y":1}]}' | ConvertFrom-Json
    $errs = Test-AcProfileObject -ProfileObject $bad
    Assert-True ($errs.Count -ge 4) ("Se esperaban >=4 errores, hubo {0}: {1}" -f $errs.Count, ($errs -join ' | '))
    $good = '{"SchemaVersion":3,"Name":"ok","IntervalMs":100,"Button":"Left","DoubleClick":false,"Points":[{"Name":"P","X":-1280,"Y":-200,"Enabled":true,"DelayMs":-1}]}' | ConvertFrom-Json
    Assert-Equal 0 (Test-AcProfileObject -ProfileObject $good).Count
}

Test-Case 'Perfiles: crear, puntos, renombrar, duplicar, exportar, importar, eliminar' {
    # Fuera de Windows solo se valida el rango numerico, por lo que se prueban coordenadas
    # negativas (monitores a la izquierda / arriba). En Windows se usan posiciones reales del
    # primer monitor, porque la validacion consulta los monitores conectados.
    if ($IsWin) {
        $m = @([ACv3.VirtualDesktop]::GetMonitors())[0]
        $pts = @(@(($m.Left + 10), ($m.Top + 20)), @(($m.Left + 200), ($m.Top + 300)), @(($m.Left + 100), ($m.Top + 50)))
    }
    else { $pts = @(@(10, 20), @(-1500, 300), @(100, -900)) }
    $p = New-AcProfile -Name 'Prueba CI'
    Add-AcPoint $p (New-AcPoint -Name 'A' -X $pts[0][0] -Y $pts[0][1])
    Add-AcPoint $p (New-AcPoint -Name 'B' -X $pts[1][0] -Y $pts[1][1])
    Add-AcPoint $p (New-AcPoint -Name 'C' -X $pts[2][0] -Y $pts[2][1])
    Save-AcProfile $p | Out-Null
    $r = Get-AcProfile 'Prueba CI'
    Assert-Equal 3 $r.Points.Count
    Assert-Equal $pts[1][0] $r.Points[1].X
    Assert-Equal 2 $r.Points[1].Order

    [void](Move-AcPoint $r $r.Points[2].Id -1)
    Assert-Equal 'C' $r.Points[1].Name
    $c = Copy-AcPoint $r $r.Points[0].Id
    Assert-Equal 4 $r.Points.Count
    Assert-True ($c.Id -ne $r.Points[0].Id) 'Id duplicado'
    Set-AcPoint -ProfileObject $r -Id $c.Id -Enabled $false -Name 'A2' | Out-Null
    Assert-Equal $false $r.Points[1].Enabled
    Save-AcProfile $r | Out-Null

    Rename-AcProfile -Name 'Prueba CI' -NewName 'Prueba Renombrada' | Out-Null
    Assert-True (Test-AcProfileExists 'Prueba Renombrada') 'renombrado'
    Assert-True (-not (Test-AcProfileExists 'Prueba CI')) 'nombre anterior'

    $dup = Copy-AcProfile -Name 'Prueba Renombrada'
    Assert-Equal 4 $dup.Points.Count

    $exp = Join-Path $tmp 'export.json'
    Export-AcProfile -Name 'Prueba Renombrada' -Path $exp | Out-Null
    $imp = Import-AcProfile -Path $exp
    Assert-True ($imp.Profile.Name -like 'Prueba Renombrada*importado*') "Nombre importado: $($imp.Profile.Name)"
    Assert-Equal 4 $imp.Profile.Points.Count

    Remove-AcProfile -Name $dup.Name
    Assert-True (-not (Test-AcProfileExists $dup.Name)) 'eliminado'
}

Test-Case 'Arrastre: ida y vuelta JSON y validacion' {
    if ($IsWin) { $m = @([ACv3.VirtualDesktop]::GetMonitors())[0]; $x = $m.Left + 50; $y = $m.Top + 60 } else { $x = 50; $y = 60 }
    $p = New-AcProfile -Name 'Arrastre CI'
    Add-AcPoint $p (New-AcPoint -Name 'Desliza' -X $x -Y $y -Action Swipe -EndX ($x + 100) -EndY ($y + 20) -SwipeMs 400)
    $p2 = ConvertFrom-AcProfileJson -Json (ConvertTo-AcProfileJson $p)
    $q = $p2.Points[0]
    Assert-Equal 'Swipe' $q.Action 'Action'
    Assert-Equal ($x + 100) $q.EndX 'EndX'
    Assert-Equal 400 $q.SwipeMs 'SwipeMs'
    $bad = (ConvertTo-AcProfileJson $p) | ConvertFrom-Json
    $bad.Points[0].SwipeMs = 10
    $eb = Test-AcProfileObject -ProfileObject $bad
    Assert-True ((@($eb) -match 'SwipeMs').Count -gt 0) ('SwipeMs fuera de rango rechazado: ' + ($eb -join ' '))
    $pc = New-AcProfile -Name 'Viejo CI'
    Add-AcPoint $pc (New-AcPoint -Name 'A' -X $x -Y $y)
    $old = (ConvertTo-AcProfileJson $pc) | ConvertFrom-Json
    $old.Points[0].PSObject.Properties.Remove('Action')
    Remove-AcProfile -Name 'Viejo CI' | Out-Null
    $eo = Test-AcProfileObject -ProfileObject $old
    Assert-Equal 0 $eo.Count ('perfil sin Action sigue siendo valido: ' + ($eo -join ' '))
    Remove-AcProfile -Name 'Arrastre CI' | Out-Null
}

Test-Case 'Macro: conversion de acciones y eliminacion multiple' {
    if ($IsWin) { $m = @([ACv3.VirtualDesktop]::GetMonitors())[0]; $x = $m.Left + 40; $y = $m.Top + 40 } else { $x = 40; $y = 40 }
    $ev = @(
        [pscustomobject]@{ X1 = $x; Y1 = $y; T1 = 1000; X2 = $x; Y2 = $y; T2 = 1050 }
        [pscustomobject]@{ X1 = $x + 60; Y1 = $y; T1 = 1550; X2 = $x + 300; Y2 = $y + 20; T2 = 1800 }
        [pscustomobject]@{ X1 = $x + 5; Y1 = $y + 5; T1 = 2800; X2 = $x + 7; Y2 = $y + 6; T2 = 2820 })
    $pts = ConvertFrom-AcMacroEvents -Events $ev
    Assert-Equal 3 $pts.Count 'acciones'
    Assert-Equal 'Click,Swipe,Click' (($pts | ForEach-Object { $_.Action }) -join ',') 'tipos'
    Assert-Equal 250 $pts[1].SwipeMs 'duracion del arrastre'
    Assert-Equal '500,1000,-1' (($pts | ForEach-Object { $_.DelayMs }) -join ',') 'retardos entre acciones'
    $p = New-AcProfileObject -Name 'Macro CI'
    foreach ($q in $pts) { Add-AcPoint $p $q }
    Assert-Equal 2 (Remove-AcPoints -ProfileObject $p -Ids @($p.Points[0].Id, $p.Points[2].Id)) 'eliminados'
    Assert-Equal 1 $p.Points.Count 'queda uno'
    Assert-Equal 1 $p.Points[0].Order 'orden renumerado'
}

Test-Case 'Importar rechaza JSON malicioso o invalido' {
    $evil = Join-Path $tmp 'evil.json'
    '{"SchemaVersion":3,"Name":"..\\..\\Windows","IntervalMs":1,"Points":[]}' | Set-Content -LiteralPath $evil -Encoding UTF8
    Assert-Throws { Import-AcProfile -Path $evil } 'Debio rechazarse'
    'no es json' | Set-Content -LiteralPath $evil -Encoding UTF8
    Assert-Throws { Import-AcProfile -Path $evil } 'Debio rechazarse (no JSON)'
}

Test-Case 'Nombre de archivo de perfil seguro' {
    Assert-Equal 'navegacion-web.json' (Get-AcProfileFileName 'Navegación Web')
    Assert-Equal 'perfil.json' (Get-AcProfileFileName '***')
}

Test-Case 'Configuracion: reparacion de valores invalidos y restauracion' {
    $cfg = Get-AcConfig
    $cfg.Theme = 'Rosa'
    $cfg.Defaults.IntervalMs = 1
    $cfg.Hotkeys.Stop = 'Z9'
    $fixed = Repair-AcConfig $cfg
    Assert-Equal 'Dark' $fixed.Theme
    Assert-Equal 2000 $fixed.Defaults.IntervalMs
    Assert-Equal 'F6' $fixed.Hotkeys.Stop
    Assert-Equal 0 (Test-AcConfigObject $fixed).Count
    Save-AcConfig | Out-Null
    Set-Content -LiteralPath (Join-Path $tmp 'config.json') -Value '{ roto' -Encoding UTF8
    $null = Import-AcConfig
    Assert-Equal 'Dark' (Get-AcConfig).Theme
    Assert-True (@(Get-ChildItem $tmp -Filter 'config.json.corrupto-*').Count -ge 1) 'Copia del archivo corrupto'
}

Test-Case 'Estadisticas: registro y exportacion CSV' {
    $null = Add-AcSessionRecord -ProfileName 'Pruebas' -StartedUtc ([DateTime]::UtcNow.AddSeconds(-5)) -Cycles 5 -Clicks 5 -ActiveSeconds 4.2 -IntervalMs 1000 -Points 1 -EndReason 'Ciclos completados'
    $null = Add-AcSessionRecord -ProfileName 'Trabajo' -StartedUtc ([DateTime]::UtcNow) -Cycles 2 -Clicks 4 -ActiveSeconds 1 -IntervalMs 500 -Points 2 -EndReason 'Detenido'
    $s = Get-AcStatisticsSummary
    Assert-Equal 2 $s.Sessions
    Assert-Equal 7 $s.TotalCycles
    Assert-Equal 9 $s.TotalClicks
    $out = Join-Path $tmp 'stats.csv'
    Export-AcStatisticsCsv -Path $out | Out-Null
    Assert-Equal 2 @(Import-Csv -LiteralPath $out -Delimiter ';').Count
}

Test-Case 'Plan del motor desde perfil (limites y teclas)' {
    $p = Get-AcProfile 'Pruebas'
    $p.Points.Clear()
    $p.Points.Add((New-AcPoint -Name 'P1' -X 5 -Y 5))
    $plan = New-AcEnginePlan -ProfileObject $p -Cycles 3 -IntervalMs 50 -Immediate -DryRun
    Assert-Equal 3 $plan.MaxCycles
    Assert-Equal 50 $plan.IntervalMs
    Assert-Equal 0 $plan.InitialDelayMs
    Assert-Equal 0x75 $plan.StopKey
    Assert-Equal $true $plan.DryRun
    $plan2 = New-AcEnginePlan -ProfileObject $p -Cycles 0
    $plan2.MaxClicks = 0; $plan2.MaxDurationSec = 0
    Assert-True (Test-AcPlanIsInfinite $plan2) 'Debe detectarse ejecucion infinita'
}

Test-Case 'Registro sin datos privados (no incluye titulos de ventanas)' {
    $log = Get-ChildItem (Join-Path $tmp 'Logs') -Filter 'autoclicker-*.log' | Select-Object -First 1
    Assert-True ($null -ne $log) 'No hay registro'
    $content = Get-Content $log.FullName -Raw
    Assert-True ($content -notmatch 'MainWindowTitle|WindowText') 'El registro no debe contener titulos de ventanas'
}

# ============================================================================
# 3. MOTOR (solo Windows)
# ============================================================================
Write-Host "`n3. Motor nativo" -ForegroundColor Cyan

Test-Case 'Escritorio virtual y monitores' {
    if (-not $IsWin) { return 'SKIP: requiere Windows' }
    [void][ACv3.Dpi]::Initialize()
    $vd = Get-AcVirtualDesktop
    Assert-True ($vd.Width -gt 0 -and $vd.Height -gt 0) "Escritorio virtual vacio: $($vd.Summary)"
    Write-Host "         $($vd.Summary) | DPI $([ACv3.Dpi]::Mode)"
    foreach ($m in (Get-AcMonitors)) { Write-Host "         $($m.ToString())" }
}

Test-Case 'Rechazo de puntos fuera de los monitores al agregar' {
    if (-not $IsWin) { return 'SKIP: requiere Windows' }
    $p = Get-AcProfile 'Pruebas'
    Assert-Throws { Add-AcPoint $p (New-AcPoint -Name 'Lejos' -X ([ACv3.VirtualDesktop]::Right + 5000) -Y 0) } 'Debio rechazar el punto'
}

Test-Case 'Validacion del plan rechaza puntos fuera de pantalla' {
    if (-not $IsWin) { return 'SKIP: requiere Windows' }
    $plan = New-Object ACv3.EnginePlan
    $pt = New-Object ACv3.ClickPoint
    $pt.X = [ACv3.VirtualDesktop]::Right + 5000; $pt.Y = 0
    $plan.Points.Add($pt)
    $errs = [ACv3.ClickEngine]::Validate($plan)
    Assert-True ($errs.Count -ge 1) 'Debio rechazar el punto'
}

Test-Case 'Simulacion: 5 ciclos a 100 ms con precision temporal (Stopwatch)' {
    if (-not $IsWin) { return 'SKIP: requiere Windows' }
    $m = @(Get-AcMonitors) | Select-Object -First 1
    $x = if ($m) { $m.Left + 5 } else { [ACv3.VirtualDesktop]::Left + 5 }
    $y = if ($m) { $m.Top + 5 } else { [ACv3.VirtualDesktop]::Top + 5 }
    $plan = New-Object ACv3.EnginePlan
    $pt = New-Object ACv3.ClickPoint; $pt.X = $x; $pt.Y = $y; $pt.Name = 'S'
    $plan.Points.Add($pt)
    $plan.IntervalMs = 100; $plan.MaxCycles = 5; $plan.DryRun = $true; $plan.VerifyPosition = $false; $plan.PollHotkeys = $false
    $eng = New-Object ACv3.ClickEngine
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $eng.Start($plan)
    Assert-True ($eng.Join(10000)) 'El motor no termino'
    $sw.Stop()
    Assert-Equal 5 $eng.Cycles 'ciclos'
    Assert-Equal 'Ciclos completados' $eng.EndReason
    # 5 ciclos => 4 intervalos de 100 ms (no hay espera tras el ultimo)
    $active = $eng.ActiveElapsed.TotalMilliseconds
    Write-Host ("         Tiempo activo: {0:N1} ms (ideal 400 ms) | total {1} ms" -f $active, $sw.ElapsedMilliseconds)
    Assert-True ($active -ge 395 -and $active -le 520) "Precision fuera de tolerancia: $active ms"
}

Test-Case 'Pausa y reanudacion no cuentan en la duracion' {
    if (-not $IsWin) { return 'SKIP: requiere Windows' }
    $plan = New-Object ACv3.EnginePlan
    $pt = New-Object ACv3.ClickPoint; $pt.X = [ACv3.VirtualDesktop]::Left + 5; $pt.Y = [ACv3.VirtualDesktop]::Top + 5
    $plan.Points.Add($pt)
    $plan.IntervalMs = 50; $plan.MaxDurationSec = 0.5; $plan.DryRun = $true; $plan.VerifyPosition = $false; $plan.PollHotkeys = $false
    $eng = New-Object ACv3.ClickEngine
    $eng.Start($plan)
    Start-Sleep -Milliseconds 150
    $eng.SetPaused($true)
    Start-Sleep -Milliseconds 400
    Assert-Equal 'Paused' ([string]$eng.State)
    $eng.SetPaused($false)
    Assert-True ($eng.Join(5000)) 'No termino'
    Assert-Equal 'Duracion maxima alcanzada' $eng.EndReason
    Assert-True ($eng.WallElapsed.TotalMilliseconds -ge 850) ("Pausa no respetada: {0} ms" -f $eng.WallElapsed.TotalMilliseconds)
    Assert-True ($eng.ActiveElapsed.TotalMilliseconds -lt 650) ("Activo: {0} ms" -f $eng.ActiveElapsed.TotalMilliseconds)
}

Test-Case 'Detener durante la espera inicial' {
    if (-not $IsWin) { return 'SKIP: requiere Windows' }
    $plan = New-Object ACv3.EnginePlan
    $pt = New-Object ACv3.ClickPoint; $pt.X = [ACv3.VirtualDesktop]::Left + 5; $pt.Y = [ACv3.VirtualDesktop]::Top + 5
    $plan.Points.Add($pt)
    $plan.InitialDelayMs = 5000; $plan.DryRun = $true; $plan.PollHotkeys = $false; $plan.MaxCycles = 10
    $eng = New-Object ACv3.ClickEngine
    $eng.Start($plan)
    Start-Sleep -Milliseconds 200
    Assert-Equal 'Waiting' ([string]$eng.State)
    $eng.Stop('prueba')
    Assert-True ($eng.Join(2000)) 'No se detuvo'
    Assert-Equal 0 $eng.Clicks
    Assert-Equal 'prueba' $eng.EndReason
}

Test-Case 'Inicializacion devuelve solo el estado de integridad' {
    $r = @(Initialize-AcEnvironment -Base $tmp -SkipIntegrity -SkipNative)
    Assert-Equal 1 $r.Count 'Initialize-AcEnvironment no debe emitir otros objetos'
    Assert-True ($null -ne $r[0].PSObject.Properties['Status']) 'Falta Status'
}

Test-Case 'Punto de entrada AutoClicker.ps1 (proceso hijo): list-profiles, add-point y simulate' {
    if (-not $IsWin) { return 'SKIP: requiere Windows' }
    $app2 = Join-Path ([System.IO.Path]::GetTempPath()) ('acv3-entry-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    Copy-Item -LiteralPath $AppBase -Destination $app2 -Recurse
    Remove-Item -LiteralPath (Join-Path $app2 'tests') -Recurse -Force
    $ps = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path $ps)) { $ps = (Get-Process -Id $PID).Path }
    $entry = Join-Path $app2 'AutoClicker.ps1'
    try {
        $out = & $ps -NoProfile -ExecutionPolicy Bypass -File $entry -Command list-profiles 2>&1 | Out-String
        Assert-Equal 0 $LASTEXITCODE "list-profiles: $out"
        Assert-True ($out -match 'Pruebas') "Salida inesperada: $out"
        $m = @([ACv3.VirtualDesktop]::GetMonitors())[0]
        $out = & $ps -NoProfile -ExecutionPolicy Bypass -File $entry -Command add-point -ProfileName Pruebas -Name E2E -X ($m.Left + 40) -Y ($m.Top + 40) 2>&1 | Out-String
        Assert-Equal 0 $LASTEXITCODE "add-point: $out"
        $out = & $ps -NoProfile -ExecutionPolicy Bypass -File $entry -Command simulate -ProfileName Pruebas -Cycles 2 -Interval 0,05 -Immediate 2>&1 | Out-String
        Assert-Equal 0 $LASTEXITCODE "simulate: $out"
        Assert-True ($out -match 'Ciclos completados') "Salida inesperada: $out"
        # Perfil nuevo sin limites: debe exigir -Yes (codigo 2)
        $null = & $ps -NoProfile -ExecutionPolicy Bypass -File $entry -Command new-profile -ProfileName SinLimites 2>&1
        $null = & $ps -NoProfile -ExecutionPolicy Bypass -File $entry -Command add-point -ProfileName SinLimites -X ($m.Left + 40) -Y ($m.Top + 40) 2>&1
        $out = & $ps -NoProfile -ExecutionPolicy Bypass -File $entry -Command simulate -ProfileName SinLimites -Immediate 2>&1 | Out-String
        Assert-Equal 2 $LASTEXITCODE "Sin limites debe exigir -Yes (codigo 2): $out"
    }
    finally { Remove-Item -LiteralPath $app2 -Recurse -Force -ErrorAction SilentlyContinue }
}

# ============================================================================
# 4. EXTREMO A EXTREMO: clic real sobre una ventana propia
# ============================================================================
Write-Host "`n4. Extremo a extremo" -ForegroundColor Cyan

Test-Case 'Clic real (SendInput) sobre un boton propio, 3 ciclos con doble clic desactivado' {
    if (-not $IsWin) { return 'SKIP: requiere Windows' }
    if ($SkipE2E) { return 'SKIP: -SkipE2E' }
    if (-not [Environment]::UserInteractive) { return 'SKIP: sesion no interactiva' }
    Add-Type -AssemblyName System.Windows.Forms
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'ACv3 E2E'; $form.TopMost = $true; $form.StartPosition = 'Manual'
    $form.Location = New-Object System.Drawing.Point(([ACv3.VirtualDesktop]::Left + 100), ([ACv3.VirtualDesktop]::Top + 100))
    $form.Size = New-Object System.Drawing.Size(300, 200)
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = 'Objetivo'; $btn.Dock = 'Fill'
    $script:e2eClicks = 0
    $btn.Add_Click({ $script:e2eClicks++ })
    $form.Controls.Add($btn)
    $form.Show(); [System.Windows.Forms.Application]::DoEvents()
    $form.Activate(); Start-Sleep -Milliseconds 300; [System.Windows.Forms.Application]::DoEvents()
    try {
        $center = $btn.PointToScreen((New-Object System.Drawing.Point(($btn.Width / 2), ($btn.Height / 2))))
        $plan = New-Object ACv3.EnginePlan
        $pt = New-Object ACv3.ClickPoint; $pt.X = $center.X; $pt.Y = $center.Y; $pt.Name = 'Boton'
        $plan.Points.Add($pt)
        $plan.IntervalMs = 150; $plan.MaxCycles = 3; $plan.PollHotkeys = $false
        $eng = New-Object ACv3.ClickEngine
        $eng.Start($plan)
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($eng.IsBusy -and $sw.ElapsedMilliseconds -lt 8000) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 5 }
        for ($i = 0; $i -lt 20; $i++) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
        if ($eng.State -eq [ACv3.EngineState]::Error) { return "SKIP: SendInput no disponible en este escritorio ($($eng.LastError))" }
        Write-Host ("         Clics enviados: {0} | recibidos por el boton: {1} | omitidos: {2}" -f $eng.Clicks, $script:e2eClicks, $eng.Skipped)
        if ($eng.Skipped -gt 0 -and $script:e2eClicks -eq 0) { return 'SKIP: no se pudo posicionar el cursor (escritorio sin entrada)' }
        Assert-Equal 3 $script:e2eClicks 'clics recibidos'
    }
    finally { $form.Close(); $form.Dispose() }
}

Test-Case 'Arrastre real (SendInput): pulsa en el inicio y suelta en el fin' {
    if (-not $IsWin) { return 'SKIP: requiere Windows' }
    if ($SkipE2E) { return 'SKIP: -SkipE2E' }
    if (-not [Environment]::UserInteractive) { return 'SKIP: sesion no interactiva' }
    Add-Type -AssemblyName System.Windows.Forms
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'ACv3 E2E arrastre'; $form.TopMost = $true; $form.StartPosition = 'Manual'
    $form.Location = New-Object System.Drawing.Point(([ACv3.VirtualDesktop]::Left + 100), ([ACv3.VirtualDesktop]::Top + 100))
    $form.Size = New-Object System.Drawing.Size(400, 250)
    $pan = New-Object System.Windows.Forms.Panel; $pan.Dock = 'Fill'
    $script:dDown = $null; $script:dUp = $null; $script:dMoves = 0
    $pan.Add_MouseDown({ param($s, $e) $script:dDown = $pan.PointToScreen($e.Location) })
    $pan.Add_MouseMove({ param($s, $e) if ($e.Button -eq 'Left') { $script:dMoves++ } })
    $pan.Add_MouseUp({ param($s, $e) $script:dUp = $pan.PointToScreen($e.Location) })
    $form.Controls.Add($pan)
    $form.Show(); [System.Windows.Forms.Application]::DoEvents()
    $form.Activate(); Start-Sleep -Milliseconds 300; [System.Windows.Forms.Application]::DoEvents()
    try {
        $a = $pan.PointToScreen((New-Object System.Drawing.Point(60, 60)))
        $plan = New-Object ACv3.EnginePlan
        $pt = New-Object ACv3.ClickPoint; $pt.X = $a.X; $pt.Y = $a.Y; $pt.Name = 'Arrastre'
        $pt.Action = 'Swipe'; $pt.EndX = $a.X + 200; $pt.EndY = $a.Y + 80; $pt.SwipeMs = 300
        $plan.Points.Add($pt)
        $plan.IntervalMs = 100; $plan.MaxCycles = 1; $plan.PollHotkeys = $false
        $eng = New-Object ACv3.ClickEngine
        $eng.Start($plan)
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($eng.IsBusy -and $sw.ElapsedMilliseconds -lt 8000) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 5 }
        for ($i = 0; $i -lt 20; $i++) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
        if ($eng.State -eq [ACv3.EngineState]::Error) { return "SKIP: SendInput no disponible en este escritorio ($($eng.LastError))" }
        Write-Host ("         Pulsado en: {0} | soltado en: {1} | movimientos con boton: {2}" -f $script:dDown, $script:dUp, $script:dMoves)
        Assert-True ($null -ne $script:dDown -and $null -ne $script:dUp) 'se recibieron pulsar y soltar'
        Assert-True ([Math]::Abs($script:dDown.X - $a.X) -le 2 -and [Math]::Abs($script:dDown.Y - $a.Y) -le 2) 'pulsar en el inicio'
        Assert-True ([Math]::Abs($script:dUp.X - $pt.EndX) -le 2 -and [Math]::Abs($script:dUp.Y - $pt.EndY) -le 2) 'soltar en el fin'
        Assert-True ($script:dMoves -ge 5) 'movimientos intermedios con el boton pulsado'
    }
    finally { $form.Close(); $form.Dispose() }
}

# ============================================================================
# RESUMEN
# ============================================================================
Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
$pass = @($script:Results | Where-Object Result -eq 'PASS').Count
$fail = @($script:Results | Where-Object Result -eq 'FAIL').Count
$skip = @($script:Results | Where-Object Result -eq 'SKIP').Count
Write-Host ''
Write-Host ("RESULTADO: {0} correctas, {1} fallidas, {2} omitidas" -f $pass, $fail, $skip) -ForegroundColor $(if ($fail -eq 0) { 'Green' } else { 'Red' })
$report = Join-Path (Join-Path $AppBase 'tests') 'last-results.json'
try { $script:Results | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $report -Encoding UTF8 } catch { Write-Verbose 'reporte' }
exit $fail
