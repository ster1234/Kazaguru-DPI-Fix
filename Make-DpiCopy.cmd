@echo off
setlocal DisableDelayedExpansion
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
set "KAZA_SOURCE=%~1"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File "%~dp0Make-DpiCopy.ps1"
set "result=%errorlevel%"
if not "%result%"=="0" echo Failed. Do not use incomplete files.
if not defined KAZA_SOURCE pause
exit /b %result%
