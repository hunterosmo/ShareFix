@echo off
rem ===========================================================================
rem Iniciar.bat - abre ShareFix con doble clic.
rem  1. Se ubica en su propia carpeta.
rem  2. Elige Windows PowerShell de 64 bits: si este .bat se abrio desde un
rem     proceso de 32 bits, usa Sysnative (asi HKLM\SOFTWARE no se redirige a
rem     WOW6432Node).
rem  3. Abre ShareFix SIN permisos de administrador. ShareFix los pide solo si
rem     elegis algo que los necesita (desactivar MPO o restaurar valores de HKLM).
rem No descarga nada ni cambia nada.
rem ===========================================================================
setlocal
cd /d "%~dp0"

set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"

if not exist "%PS%" (
    echo No se encontro Windows PowerShell en este equipo.
    pause
    exit /b 1
)

start "" "%PS%" -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0ShareFix.ps1"
exit /b 0
