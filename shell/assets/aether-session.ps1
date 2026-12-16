# Aether as your sign-in shell, instead of Explorer (this user only).
#
#   aether-session.ps1            shows which shell you sign in to
#   aether-session.ps1 -Enable    sign in to Aether from the next sign-in (the old setting is saved first)
#   aether-session.ps1 -Disable   back to Explorer from the next sign-in (puts the saved setting back)
#
# With Aether as the shell, "Aether.exe --session" starts your startup apps (Task Manager's Startup list, minus the
# ones switched off there) and then Aether. Stuck without a shell? Ctrl+Alt+Del > Task Manager > Run new task >
# explorer   (and run this with -Disable).
param([switch]$Enable, [switch]$Disable)
$ErrorActionPreference = 'Stop'

$key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon'
$backup = Join-Path $env:LOCALAPPDATA 'AetherShell\shell-backup.json'
$pkg = Split-Path (Split-Path $PSScriptRoot)   # ...\CaelestiaShell\config\assets -> ...\CaelestiaShell
if (-not (Test-Path "$pkg\Aether.exe")) {   # run from elsewhere: the installed copy (Settings > Apps entry)
    $pkg = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AetherShell' -Name InstallLocation -ErrorAction SilentlyContinue).InstallLocation
}
$launcher = if ($pkg) { Join-Path $pkg 'Aether.exe' } else { 'Aether.exe' }
$aether = "`"$launcher`" --session"
$was = $aether -replace '\\Aether\.exe"', '\Caelestia.exe"'   # the launcher's old name: a sign-in set up back then still counts as Aether

function Get-Shell { (Get-ItemProperty $key -Name Shell -ErrorAction SilentlyContinue).Shell }

if ($Enable) {
    if (-not (Test-Path $launcher)) { Write-Host "Aether.exe not found at $launcher" -ForegroundColor Red; exit 1 }
    $current = Get-Shell
    if ($current -eq $was -and $was -ne $aether) { Set-ItemProperty $key -Name Shell -Value $aether -Type String; $current = $aether }
    if ($current -eq $aether) { Write-Host 'Aether is already your sign-in shell.'; exit 0 }
    New-Item -ItemType Directory -Force (Split-Path $backup) | Out-Null
    @{ had = [bool]$current; shell = $current; saved = (Get-Date).ToString('s') } | ConvertTo-Json | Set-Content $backup -Encoding utf8
    Set-ItemProperty $key -Name Shell -Value $aether -Type String
    Write-Host "Done: you sign in to Aether from the next sign-in. Saved the old setting to $backup." -ForegroundColor Green
    Write-Host 'Back to Explorer any time: the "Back to Explorer" shortcut on the desktop, or this script with -Disable.'
    exit 0
}

if ($Disable) {
    if (Test-Path $backup) {
        $saved = Get-Content $backup -Raw | ConvertFrom-Json
        if ($saved.had) { Set-ItemProperty $key -Name Shell -Value $saved.shell -Type String }
        else { Remove-ItemProperty $key -Name Shell -ErrorAction SilentlyContinue }
        Remove-Item $backup
    } elseif ((Get-Shell) -in $aether, $was) {
        Remove-ItemProperty $key -Name Shell -ErrorAction SilentlyContinue
    }
    # Windows signing you in by itself (Aether's autologon) goes too: without Aether's lock screen at sign-in it would
    # open the desktop to anyone. AetherSignIn.exe --off asks for administrator once.
    $mark = Join-Path $env:LOCALAPPDATA 'AetherShell\lock-at-signin'
    if (Test-Path $mark) {
        $signin = if ($pkg) { Join-Path $pkg 'AetherSignIn.exe' } else { '' }
        $off = $false
        if ($signin -and (Test-Path $signin)) {
            try { $off = (Start-Process $signin -ArgumentList '--off' -Verb RunAs -Wait -PassThru).ExitCode -eq 0 } catch { }
        }
        if ($off) { Remove-Item $mark -ErrorAction SilentlyContinue }
        else { Write-Host 'Windows still signs you in by itself: turn it off with netplwiz ("Users must enter a user name and password").' -ForegroundColor Yellow }
    }
    Write-Host 'Done: you sign in to Explorer again from the next sign-in.' -ForegroundColor Green
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
    exit 0
}

$current = Get-Shell
if ($current -in $aether, $was) { Write-Host 'You sign in to: Aether (Aether.exe --session)' }
elseif ($current) { Write-Host "You sign in to: $current (your own setting)" }
else { Write-Host 'You sign in to: Explorer (Windows default)' }
