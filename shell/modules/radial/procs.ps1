# Aether radial menu - the Tasks panel's sampler (AGPL-3.0-or-later, part of the Aether shell).
# Runs only while the Tasks panel is open. Every ~1.5 s it prints one line of JSON: the machine's CPU and memory, and
# every program (processes grouped by name, as Task Manager's "Apps / Background" rows) with its CPU % since the
# last line, its memory and its process ids. The panel stops this process when it closes.
$ErrorActionPreference = 'SilentlyContinue'
$n = [Environment]::ProcessorCount
$os = Get-CimInstance Win32_OperatingSystem
$totalMem = [double]$os.TotalVisibleMemorySize * 1024
$prev = @{}
$last = [DateTime]::UtcNow
$first = $true
while ($true) {
    $now = [DateTime]::UtcNow
    $dt = [Math]::Max(0.2, ($now - $last).TotalSeconds)
    $last = $now
    $cur = @{}
    $groups = @{}
    $sum = 0.0
    foreach ($p in [System.Diagnostics.Process]::GetProcesses()) {
        if ($p.Id -eq 0) { continue }
        $cpu = 0.0
        try { $cpu = $p.TotalProcessorTime.TotalSeconds } catch {}
        $cur[$p.Id] = $cpu
        $d = 0.0
        if ($prev.ContainsKey($p.Id)) { $d = [Math]::Max(0.0, $cpu - $prev[$p.Id]) }
        $sum += $d
        $name = $p.ProcessName
        $g = $groups[$name]
        if (-not $g) {
            $g = [ordered]@{ n = $name; c = 0.0; m = 0.0; k = 0; ids = New-Object System.Collections.ArrayList; t = ''; w = $false }
            $groups[$name] = $g
        }
        $g.c += $d
        $g.m += $p.WorkingSet64
        $g.k++
        [void]$g.ids.Add($p.Id)
        if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
            $g.w = $true
            if (-not $g.t) { $g.t = $p.MainWindowTitle }
        }
    }
    $prev = $cur
    if ($first) {
        $first = $false
        Start-Sleep -Milliseconds 600
        continue
    }
    $free = [double](Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1024
    $rows = foreach ($g in $groups.Values) {
        [ordered]@{
            n = $g.n
            c = [Math]::Round(100.0 * $g.c / ($dt * $n), 1)
            m = [Math]::Round($g.m / 1MB, 1)
            k = $g.k
            ids = @($g.ids)
            t = $g.t
            w = $g.w
        }
    }
    $out = [ordered]@{
        cpu = [Math]::Round([Math]::Min(100.0, 100.0 * $sum / ($dt * $n)), 1)
        used = [Math]::Round(($totalMem - $free) / 1GB, 2)
        total = [Math]::Round($totalMem / 1GB, 2)
        cores = $n
        procs = $cur.Count
        rows = @($rows)
    }
    [Console]::Out.WriteLine(($out | ConvertTo-Json -Compress -Depth 4))
    [Console]::Out.Flush()
    Start-Sleep -Milliseconds 1500
}
