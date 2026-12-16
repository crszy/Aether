# Parks Aether: stops the Caelestia shell (the QML desktop: bar, panels, this window) and leaves AetherWM
# running, so windows keep tiling while a game has the whole machine.
# Measured while parked (2026-11-24): AetherWM 27 MB, 0 % CPU, 0 % GPU, 36 MB VRAM - that is the floor.
# The running shell cannot go that low: Qt + the QML scene are ~150 MB with Settings closed, ~590 MB with it open.
#
# Recovery: a one-shot scheduled task ("AetherRestore") starts the shell again after -Hours. It is created
# BEFORE anything is stopped, and a park that cannot create it aborts with the shell still running - a parked
# desktop with no bar, no taskbar and no hotkeys would otherwise have nothing left to bring it back.
param([int]$Hours = 2, [switch]$Detached, [switch]$Restore, [string]$Start)

$log = Join-Path $env:LOCALAPPDATA 'AetherShell\park.log'
function Note($m) { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $m" | Out-File -FilePath $log -Append -Encoding utf8 }

# What the task runs. The shell may be back already (started by hand, or by signing in after a restart), and a plain
# Aether.exe would then open Settings over whatever is on screen: start it only when it is not there.
if ($Restore) {
    $qs = (Join-Path (Split-Path $Start) 'qs') + '\'
    function ShellUp {   # no path = a process this task may not look into (it runs as administrator): count it as ours
        [bool]@(Get-Process qsw, qs -ErrorAction SilentlyContinue | Where-Object { -not $_.Path -or $_.Path.StartsWith($qs, 'OrdinalIgnoreCase') })
    }
    # Windows just started (the timer ran out while the PC was off): the sign-in start may still be on its way
    $boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
    while (-not (ShellUp) -and ((Get-Date) - $boot).TotalMinutes -lt 5) { Start-Sleep -Seconds 5 }
    if (ShellUp) {
        Note 'restore: the shell is back already, nothing to start'
    } else {
        Note "restore: starting $Start"
        Start-Process -FilePath $Start -WorkingDirectory (Split-Path $Start)
    }
    schtasks.exe /delete /tn AetherRestore /f 2>&1 | Out-Null   # one shot: do not leave it behind
    exit 0
}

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
$launcher = $null
foreach ($q in @(Get-CimInstance Win32_Process -Filter "Name = 'qsw.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -and $_.CommandLine -like '*aether*shell.qml*' })) {
    $dir = Split-Path (Split-Path $q.ExecutablePath)
    $launcher = 'Aether.exe', 'Caelestia.exe' | ForEach-Object { Join-Path $dir $_ } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($launcher) { break }
}
if (-not $launcher) {
    Note 'park aborted: the launcher of the running shell was not found, shell left running'
    exit 1
}

$ok = $false
try {
    # conhost --headless: no console window flashing up over a game
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Restore -Start `"$launcher`""
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddHours($Hours)
    # the defaults skip the run on battery, and drop it when the PC was asleep or off at that time
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
    Register-ScheduledTask -TaskName 'AetherRestore' -Action $action -Trigger $trigger -Settings $settings -Force -ErrorAction Stop | Out-Null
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
