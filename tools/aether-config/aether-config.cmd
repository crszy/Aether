@echo off
where pwsh >nul 2>nul
if %errorlevel%==0 (pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0aether-config.ps1" %*) else (powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0aether-config.ps1" %*)
