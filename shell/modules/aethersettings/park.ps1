# Parks Aether: stops the Caelestia shell (the QML desktop: bar, panels, this window) and leaves AetherWM
# running, so windows keep tiling while a game has the whole machine.
# Measured while parked (2026-11-24): AetherWM 27 MB, 0 % CPU, 0 % GPU, 36 MB VRAM - that is the floor.
# The running shell cannot go that low: Qt + the QML scene are ~150 MB with Settings closed, ~590 MB with it open.
#
# Recovery: a one-shot scheduled task ("AetherRestore") starts the shell again after -Hours. It is created
# BEFORE anything is stopped, and a park that cannot create it aborts with the shell still running - a parked
# desktop with no bar, no taskbar and no hotkeys would otherwise have nothing left to bring it back.
param([int]$Hours = 2, [switch]$Detached)

$log = Join-Path $env:LOCALAPPDATA 'AetherShell\park.log'
function Note($m) { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $m" | Out-File -FilePath $log -Append -Encoding utf8 }

# The shell kills its child processes when it exits, and stopping the shell is this script's last act. Do the work
# from a process that does not belong to the shell.
if (-not $Detached) {
    $cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -Hours $Hours -Detached"
    Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmd } | Out-Null
    exit 0
}

Start-Sleep -Seconds 2
if ($Hours -lt 1) { $Hours = 1 }
Note "park requested (hours=$Hours)"

# the launcher of the copy that runs now (<install>\qs\qsw.exe -> <install>\Aether.exe): that is what comes back
$start = $null
foreach ($q in @(Get-CimInstance Win32_Process -Filter "Name = 'qsw.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -and $_.CommandLine -like '*aether*shell.qml*' })) {
    $dir = Split-Path (Split-Path $q.ExecutablePath)
    $start = 'Aether.exe', 'Caelestia.exe' | ForEach-Object { Join-Path $dir $_ } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($start) { break }
}
if (-not $start) {
    Note 'park aborted: the launcher of the running shell was not found, shell left running'
    exit 1
}

$ok = $false
try {
    $action = New-ScheduledTaskAction -Execute "`"$start`"" -WorkingDirectory (Split-Path $start)
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddHours($Hours)
    Register-ScheduledTask -TaskName 'AetherRestore' -Action $action -Trigger $trigger -Force -ErrorAction Stop | Out-Null
    $ok = $true
} catch {
    Note "scheduled task failed: $($_.Exception.Message)"
}
if (-not $ok) {
    Note 'park aborted: no restore task, shell left running'
    exit 1
}
Note ('restore task set for ' + (Get-Date).AddHours($Hours).ToString('yyyy-MM-dd HH:mm'))

# the supervisor first: it restarts the shell the instant the shell dies (that is how twins appeared)
foreach ($p in @(Get-Process Aether, Caelestia -ErrorAction SilentlyContinue | Where-Object { $_.Path -and (Test-Path (Join-Path (Split-Path $_.Path) 'qs\qsw.exe')) })) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
Get-CimInstance Win32_Process -Filter "Name = 'qsw.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -like '*aether*shell.qml*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

Note 'shell stopped; AetherWM left running'
