@echo off
:: ============================================================================
:: AutoClicker Secure Portable v3.0 - Lanzador (Windows)
:: Uso:
::   Ejecutar.bat              Interfaz grafica (solicita administrador)
::   Ejecutar.bat cli          Menu de consola
::   Ejecutar.bat sinadmin     Sin elevacion (no podra hacer clic en ventanas
::                             que se ejecuten como administrador)
::   Ejecutar.bat cli sinadmin Combinacion
:: La politica de ejecucion solo se omite para ESTE proceso (no se modifica
:: la configuracion del sistema).
:: ============================================================================
setlocal EnableExtensions
title AutoClicker Secure Portable v3.0
chcp 65001 >nul 2>&1

set "APPDIR=%~dp0"
set "MODE=GUI"
set "NOADMIN="
for %%A in (%*) do (
    if /I "%%~A"=="cli" set "MODE=CLI"
    if /I "%%~A"=="gui" set "MODE=GUI"
    if /I "%%~A"=="sinadmin" set "NOADMIN=1"
    if /I "%%~A"=="noadmin" set "NOADMIN=1"
)

:: --- Archivo principal -------------------------------------------------------
if not exist "%APPDIR%AutoClicker.ps1" (
    echo.
    echo [ERROR] No se encuentra AutoClicker.ps1 en:
    echo         "%APPDIR%"
    echo Copie la carpeta completa de la aplicacion.
    echo.
    pause
    exit /b 1
)

:: --- PowerShell disponible ---------------------------------------------------
set "PSEXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PSEXE%" set "PSEXE=powershell.exe"

:: --- Elevacion (UAC) ---------------------------------------------------------
if defined NOADMIN goto run
fltmc >nul 2>&1
if not errorlevel 1 goto run

echo.
echo  Solicitando permisos de administrador (UAC)...
echo  (Use "Ejecutar.bat sinadmin" para iniciar sin elevacion)
"%PSEXE%" -NoProfile -Command "try { Start-Process -FilePath '%~f0' -ArgumentList '%MODE% __elevated' -Verb RunAs -WorkingDirectory '%APPDIR:~0,-1%' -ErrorAction Stop } catch { exit 1 }"
if errorlevel 1 (
    echo.
    echo [AVISO] Elevacion cancelada o rechazada. Se iniciara sin administrador.
    echo.
    goto run
)
exit /b 0

:run
cd /d "%APPDIR%"
"%PSEXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File "%APPDIR%AutoClicker.ps1" -Mode %MODE%
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo.
    echo [ERROR] La aplicacion finalizo con codigo %RC%.
    echo Revise la carpeta "%APPDIR%Logs" para mas detalles.
    echo.
    pause
)
endlocal & exit /b %RC%
