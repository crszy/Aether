# What Aether costs right now, split by process and by the card. One line of JSON, -1 where a number
# could not be read:
#   shellRam/shellCpu/shellGpu   the Quickshell/Caelestia shells (MB, % of the whole machine, % of GPU engines)
#   wmRam/wmCpu/wmGpu            AetherWM (aetherwm.exe)
#   gpu                          every GPU engine of every process summed: "how busy the card is"
#   vram/vramShell/vramWm        GPU-local memory in MB
#   memPct                       whole machine RAM in use
#   top/topGpu                   busiest process that is NOT Aether (a game, usually)
#   helpers/helperRam            the shell's helper children (counted inside shellRam/Cpu/Gpu too)
# One Get-Counter call (~2 s) answers all the GPU questions; CPU is the delta measured across that call,
# so there is no extra sleep and the window is longer than the old 0.6 s.
$ErrorActionPreference = 'SilentlyContinue'

$shells = @(Get-Process -Name qsw, quickshell, Aether, Caelestia -ErrorAction SilentlyContinue |
    Where-Object { $_.ProcessName -ne 'Aether' -or ($_.Path -and (Test-Path (Join-Path (Split-Path $_.Path) 'qs\qsw.exe'))) })   # another program is called Aether too
$wm = @(Get-Process -Name aetherwm -ErrorAction SilentlyContinue)

# The shell's own helpers are part of its cost: widgets and services start PowerShell/cmd children (a bar widget
# polling a sensor runs one per monitor), and Ryoku's daemons. Only helper-type programs below the shell count -
# never an app the launcher started (that is the user's app, not Aether) - and never this script itself.
$helperNames = @('powershell.exe', 'pwsh.exe', 'cmd.exe', 'conhost.exe', 'wscript.exe', 'cscript.exe', 'node.exe',
    'ryoku-shell.exe', 'ryogami.exe', 'ryoku-rashin.exe', 'ryoku-wm-hyprland.exe')
$helperCount = 0
$ramHelpers = 0
if ($shells.Count -gt 0) {
    $all = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
    $kids = @{}
    foreach ($p in $all) {
        $pp = [int]$p.ParentProcessId
        if (-not $kids.ContainsKey($pp)) { $kids[$pp] = New-Object System.Collections.ArrayList }
        [void]$kids[$pp].Add($p)
    }
    $seen = @{}
    $queue = New-Object System.Collections.Queue
    foreach ($s in $shells) { $queue.Enqueue([int]$s.Id); $seen[[int]$s.Id] = 1 }
    $helpers = @()
    while ($queue.Count -gt 0) {
        $id = $queue.Dequeue()
        if (-not $kids.ContainsKey($id)) { continue }
        foreach ($c in $kids[$id]) {
            $cid = [int]$c.ProcessId
            if ($seen.ContainsKey($cid) -or $cid -eq $PID) { continue }
            $seen[$cid] = 1
            if ($helperNames -contains ([string]$c.Name).ToLower()) { $helpers += $c; $queue.Enqueue($cid) }
        }
    }
    $helperCount = $helpers.Count
    if ($helperCount -gt 0) {
        $ramHelpers = [math]::Round((($helpers | Measure-Object WorkingSetSize -Sum).Sum) / 1MB)
        $shells = @($shells) + @(Get-Process -Id @($helpers | ForEach-Object { [int]$_.ProcessId }) -ErrorAction SilentlyContinue)
    }
}
$shellIds = @($shells | ForEach-Object { $_.Id })
$wmIds = @($wm | ForEach-Object { $_.Id })

$ramShell = -1
$ramWm = -1
if ($shells.Count -gt 0) { $ramShell = [math]::Round((($shells | Measure-Object WorkingSet64 -Sum).Sum) / 1MB) }
if ($wm.Count -gt 0) { $ramWm = [math]::Round((($wm | Measure-Object WorkingSet64 -Sum).Sum) / 1MB) }

$cores = [Environment]::ProcessorCount
if ($cores -lt 1) { $cores = 1 }

function SumCpu($ids) {
    if ($ids.Count -eq 0) { return -1 }
    $p = @(Get-Process -Id $ids -ErrorAction SilentlyContinue)
    if ($p.Count -eq 0) { return -1 }
    return (($p | Measure-Object CPU -Sum).Sum)
}
function SumGpu($ids, $map) {
    if ($ids.Count -eq 0) { return -1 }
    $t = 0.0
    foreach ($i in $ids) { if ($map.ContainsKey([int]$i)) { $t += $map[[int]$i] } }
    return [math]::Round($t)
}
function SumVram($ids, $map) {
    if ($ids.Count -eq 0) { return -1 }
    $t = 0.0
    foreach ($i in $ids) { if ($map.ContainsKey([int]$i)) { $t += $map[[int]$i] } }
    return [math]::Round($t / 1MB)
}

$t0 = Get-Date
$cpuShell1 = SumCpu $shellIds
$cpuWm1 = SumCpu $wmIds

$samples = @()
try {
    $samples = (Get-Counter -Counter '\GPU Engine(*)\Utilization Percentage', '\GPU Process Memory(*)\Local Usage', '\Memory\% Committed Bytes In Use' -ErrorAction Stop).CounterSamples
} catch { }

$cpuShell2 = SumCpu $shellIds
$cpuWm2 = SumCpu $wmIds
$dt = ((Get-Date) - $t0).TotalSeconds
if ($dt -lt 0.2) { $dt = 0.6 }

$cpuShell = -1
$cpuWm = -1
if ($cpuShell1 -ge 0 -and $cpuShell2 -ge $cpuShell1) {
    $cpuShell = [math]::Round((($cpuShell2 - $cpuShell1) / $dt / $cores) * 100)
    if ($cpuShell -lt 0) { $cpuShell = 0 }
}
if ($cpuWm1 -ge 0 -and $cpuWm2 -ge $cpuWm1) {
    $cpuWm = [math]::Round((($cpuWm2 - $cpuWm1) / $dt / $cores) * 100)
    if ($cpuWm -lt 0) { $cpuWm = 0 }
}

$gpu = -1
$gpuShell = -1
$gpuWm = -1
$vram = -1
$vramShell = -1
$vramWm = -1
$memPct = -1
$top = ''
$topGpu = -1

$eng = @($samples | Where-Object { $_.Path -like '*gpu engine*' })
if ($eng.Count -gt 0) {
    $sum = ($eng | Measure-Object CookedValue -Sum).Sum
    if ($null -ne $sum) { $gpu = [math]::Round($sum) }
    $byPid = @{}
    foreach ($e in $eng) {
        if ($e.InstanceName -match 'pid_(\d+)') {
            $p = [int]$Matches[1]
            if (-not $byPid.ContainsKey($p)) { $byPid[$p] = 0.0 }
            $byPid[$p] += $e.CookedValue
        }
    }
    $gpuShell = SumGpu $shellIds $byPid
    $gpuWm = SumGpu $wmIds $byPid
    $bestPid = -1
    $best = 0.5
    # the compositor and the shell/system parts of Windows are not "the other app" on the card; a game is
    $system = @('dwm', 'csrss', 'winlogon', 'wininit', 'explorer', 'SearchHost', 'ShellExperienceHost', 'StartMenuExperienceHost', 'System', 'Idle', 'Registry', 'MsMpEng', 'TextInputHost', 'RuntimeBroker')
    foreach ($k in $byPid.Keys) {
        if ($shellIds -contains $k -or $wmIds -contains $k) { continue }
        if ($byPid[$k] -gt $best) { $best = $byPid[$k]; $bestPid = $k }
    }
    if ($bestPid -gt 0) {
        $pr0 = Get-Process -Id $bestPid -ErrorAction SilentlyContinue
        if ($pr0 -and ($system -contains [string]$pr0.ProcessName)) { $bestPid = -1 }
    }
    if ($bestPid -gt 0) {
        $pr = Get-Process -Id $bestPid -ErrorAction SilentlyContinue
        if ($pr) { $top = [string]$pr.ProcessName; $topGpu = [math]::Round($best) }
    }
}

$vm = @($samples | Where-Object { $_.Path -like '*gpu process memory*' })
if ($vm.Count -gt 0) {
    $byV = @{}
    foreach ($m in $vm) {
        if ($m.InstanceName -match 'pid_(\d+)') {
            $p = [int]$Matches[1]
            if (-not $byV.ContainsKey($p)) { $byV[$p] = 0.0 }
            $byV[$p] += $m.CookedValue
        }
    }
    $vsum = ($vm | Measure-Object CookedValue -Sum).Sum
    if ($null -ne $vsum) { $vram = [math]::Round($vsum / 1MB) }
    $vramShell = SumVram $shellIds $byV
    $vramWm = SumVram $wmIds $byV
}

$mm = @($samples | Where-Object { $_.Path -like '*committed bytes*' })
if ($mm.Count -gt 0) { $memPct = [math]::Round($mm[0].CookedValue) }

[ordered]@{
    shellRam = $ramShell; shellCpu = $cpuShell; shellGpu = $gpuShell
    wmRam = $ramWm; wmCpu = $cpuWm; wmGpu = $gpuWm
    gpu = $gpu; vram = $vram; vramShell = $vramShell; vramWm = $vramWm
    memPct = $memPct; top = $top; topGpu = $topGpu
    helpers = $helperCount; helperRam = $ramHelpers
} | ConvertTo-Json -Compress
