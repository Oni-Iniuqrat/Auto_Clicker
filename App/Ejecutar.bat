bat
@echo off
setlocal EnableExtensions
chcp 65001 >nul 2>&1

:: ============================================================================
:: AutoClicker Secure Portable v3.1
:: Lanzador principal para Windows
::
:: Uso:
::   Ejecutar.bat              Interfaz grafica (solicita administrador)
::   Ejecutar.bat gui          Interfaz grafica
::   Ejecutar.bat cli          Menu de consola
::   Ejecutar.bat sinadmin     Sin elevacion de privilegios
::   Ejecutar.bat cli sinadmin Consola sin elevacion
::
:: Seguridad:
::   - No modifica la politica de ejecucion del sistema.
::   - PowerShell utiliza Bypass unicamente para este proceso.
::   - La elevacion se solicita mediante UAC.
:: ============================================================================

title AutoClicker Secure Portable v3.1

set "APPDIR=%~dp0"
set "MODE=GUI"
set "NOADMIN="

:: ============================================================================
:: CONFIGURACION DE PARAMETROS
:: ============================================================================

for %%A in (%*) do (
    if /I "%%~A"=="cli" set "MODE=CLI"
    if /I "%%~A"=="gui" set "MODE=GUI"
    if /I "%%~A"=="sinadmin" set "NOADMIN=1"
    if /I "%%~A"=="noadmin" set "NOADMIN=1"
)

:: ============================================================================
:: ENCABEZADO
:: ============================================================================

:header
cls
echo.
echo  ================================================================
echo.
echo                AUTOCLICKER SECURE PORTABLE
echo                         Version 3.1
echo.
echo  ================================================================
echo.
echo   Modo de ejecucion : %MODE%
if defined NOADMIN (
    echo   Privilegios       : Usuario normal
) else (
    echo   Privilegios       : Administrador (UAC)
)
echo.
echo  ----------------------------------------------------------------
echo.

:: ============================================================================
:: VALIDACION DE ARCHIVOS
:: ============================================================================

if not exist "%APPDIR%AutoClicker.ps1" (
    echo  [ERROR] No se encuentra el archivo principal.
    echo.
    echo  Archivo esperado:
    echo  "%APPDIR%AutoClicker.ps1"
    echo.
    echo  SOLUCION:
    echo  Verifique que la carpeta de la aplicacion este completa.
    echo.
    pause
    exit /b 1
)

:: ============================================================================
:: DETECCION DE POWERSHELL
:: ============================================================================

set "PSEXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"

if not exist "%PSEXE%" (
    set "PSEXE=powershell.exe"
)

echo  [OK] Archivo principal localizado.
echo  [OK] PowerShell preparado.
echo.

:: ============================================================================
:: ELEVACION DE PRIVILEGIOS
:: ============================================================================

if defined NOADMIN goto run

fltmc >nul 2>&1
if not errorlevel 1 goto run

echo  [UAC] Se requieren permisos de administrador.
echo.
echo  Solicitando autorizacion de Windows...
echo.
echo  Si no desea elevar privilegios, utilice:
echo  Ejecutar.bat sinadmin
echo.

"%PSEXE%" -NoProfile -Command "try { Start-Process -FilePath '%~f0' -ArgumentList '%MODE% __elevated' -Verb RunAs -WorkingDirectory '%APPDIR:~0,-1%' -ErrorAction Stop } catch { exit 1 }"

if errorlevel 1 (
    echo.
    echo  [AVISO] No se obtuvieron permisos administrativos.
    echo.
    echo  Se intentara iniciar la aplicacion como usuario normal.
    echo.
    timeout /t 3 >nul
    goto run
)

exit /b 0

:: ============================================================================
:: EJECUCION DE LA APLICACION
:: ============================================================================

:run
cd /d "%APPDIR%"

echo  ================================================================
echo.
echo  Iniciando AutoClicker Secure Portable...
echo.
echo  ================================================================
echo.

"%PSEXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File "%APPDIR%AutoClicker.ps1" -Mode %MODE%

set "RC=%ERRORLEVEL%"

:: ============================================================================
:: RESULTADO DE EJECUCION
:: ============================================================================

if "%RC%"=="0" goto success

echo.
echo  ================================================================
echo.
echo                     ERROR DE EJECUCION
echo.
echo  ================================================================
echo.
echo  La aplicacion finalizo con codigo: %RC%
echo.
echo  Revise los registros de diagnostico en:
echo.
echo  "%APPDIR%Logs"
echo.
echo  Si el problema persiste, compruebe los permisos
echo  y los archivos de la aplicacion.
echo.
pause

endlocal & exit /b %RC%

:success
echo.
echo  ================================================================
echo.
echo              AutoClicker finalizado correctamente.
echo.
echo  ================================================================
echo.

endlocal & exit /b 0
