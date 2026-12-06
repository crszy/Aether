@echo off
rem aether: Aether's Linux terminal (Git Bash with Hyprland's tools, see aether-bashrc).
rem   aether                      open it in this window
rem   aether port <url|folder>    port a Quickshell shell
rem   aether <linux command>      run one command in it
rem   aether status|say|talk|ask|topic|page ...   Aether Studio (aether.mjs), as before
setlocal
set "AETHER_BIN=%~dp0"
set "AETHER_HOME=%~dp0.."
set "AETHER_WIN_TEMP=%TEMP%"

set "A1=%~1"
for %%c in (status say talk stop ask topic attach page) do if /i "%A1%"=="%%c" if exist "%USERPROFILE%\.local\bin\aether.mjs" (
    node "%USERPROFILE%\.local\bin\aether.mjs" %*
    exit /b
)

set "BASH="
for %%p in ("%ProgramFiles%\Git\bin\bash.exe" "%LOCALAPPDATA%\Programs\Git\bin\bash.exe" "%ProgramW6432%\Git\bin\bash.exe") do (
    if not defined BASH if exist "%%~p" set "BASH=%%~p"
)
if not defined BASH for /f "delims=" %%g in ('where git.exe 2^>nul') do (
    if not defined BASH if exist "%%~dpg..\bin\bash.exe" set "BASH=%%~dpg..\bin\bash.exe"
)
if not defined BASH (
    echo aether: needs Git for Windows ^(Git Bash^): winget install Git.Git
    exit /b 1
)

rem UTF-8 for the banner and Linux tools' output, the old code page back after
set "CP="
for /f "tokens=2 delims=:." %%x in ('chcp') do set "CP=%%x"
chcp 65001 >nul
"%BASH%" "%~dp0aether" %*
set "RC=%ERRORLEVEL%"
if defined CP chcp %CP% >nul
exit /b %RC%
