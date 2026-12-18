@echo off
setlocal
cd /d "%~dp0"
where pwsh.exe >nul 2>&1
if errorlevel 1 (
  echo PowerShell 7 was not found. Open PowerShell 7 and run the script with -STA.
  pause
  exit /b 1
)
pwsh.exe -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0LuVideoStudio.ps1" %*
if errorlevel 1 pause
