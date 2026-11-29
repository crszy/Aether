# Wallpaper Engine helper for Aether (no Explorer). "open": load each monitor's chosen wallpaper from WE's config.json
# (WE does not do it itself without Explorer, so the desktop stays black). "pause" / "play": game mode.
# "stop": unload every wallpaper (you picked a normal one in Aether) so WE holds no memory or GPU.
param([string]$Action = "open", [string]$Target = "")   # "pick" <project.json>: show that wallpaper (Aether picker)
# "desktop-show" / "desktop-hide": AetherWM's stand-in Progman (no Explorer) is black when WE isn't drawing and sits
# over Aether's wallpaper - hide it then, show it again for WE. A real Explorer Progman is never touched.
if ($Action -like "desktop-*") {
    Add-Type -Namespace AetherWe -Name U -MemberDefinition '[DllImport("user32.dll")] public static extern System.IntPtr FindWindow(string c, string t); [DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr h, int n); [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(System.IntPtr h, out int p);'
    $h = [AetherWe.U]::FindWindow("Progman", "Program Manager")
    if ($h -eq [IntPtr]::Zero) { exit 0 }
    $owner = 0; [void][AetherWe.U]::GetWindowThreadProcessId($h, [ref]$owner)
    if ((Get-Process -Id $owner -ErrorAction SilentlyContinue).Name -eq "explorer") { exit 0 }
    [void][AetherWe.U]::ShowWindow($h, $(if ($Action -eq "desktop-show") { 8 } else { 0 }))   # SW_SHOWNA / SW_HIDE
    exit 0
}
# "rects": print "x,y,w,h" for every screen Wallpaper Engine is drawing on (its windows inside the desktop), so
# Aether keeps its own wallpaper on the other screens instead of leaving them black.
if ($Action -eq "rects") {
    Add-Type -Namespace AetherWe -Name R -MemberDefinition @"
public delegate bool EP(System.IntPtr h, System.IntPtr l);
[DllImport("user32.dll")] public static extern bool EnumWindows(EP f, System.IntPtr l);
[DllImport("user32.dll")] public static extern bool EnumChildWindows(System.IntPtr p, EP f, System.IntPtr l);
[DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(System.IntPtr h, out int p);
[DllImport("user32.dll")] public static extern bool GetWindowRect(System.IntPtr h, out RECT r);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(System.IntPtr h);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(System.IntPtr h, System.Text.StringBuilder s, int n);
public struct RECT { public int L, T, R, B; }
"@
    $ids = @(Get-Process wallpaper64, wallpaper32 -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    if ($ids.Count -eq 0) { exit 0 }
    $script:seen = @{}
    $child = [AetherWe.R+EP]{ param($h, $l)
        $p = 0; [void][AetherWe.R]::GetWindowThreadProcessId($h, [ref]$p)
        if ($ids -contains $p -and [AetherWe.R]::IsWindowVisible($h)) {
            $r = New-Object AetherWe.R+RECT; [void][AetherWe.R]::GetWindowRect($h, [ref]$r)
            if (($r.R - $r.L) -gt 200 -and ($r.B - $r.T) -gt 200) { $script:seen["{0},{1},{2},{3}" -f $r.L, $r.T, ($r.R - $r.L), ($r.B - $r.T)] = 1 }
        }
        $true }
    $top = [AetherWe.R+EP]{ param($h, $l)
        $sb = New-Object System.Text.StringBuilder 32; [void][AetherWe.R]::GetClassName($h, $sb, 32)
        if ($sb.ToString() -eq "WorkerW" -or $sb.ToString() -eq "Progman") { [void][AetherWe.R]::EnumChildWindows($h, $child, [IntPtr]::Zero) }
        $true }
    [void][AetherWe.R]::EnumWindows($top, [IntPtr]::Zero)
    $script:seen.Keys | ForEach-Object { $_ }
    exit 0
}
# "library": every wallpaper WE has (workshop subscriptions, your own projects, its defaults) as JSON lines
# {file, preview, title, type} for Aether's wallpaper picker (Super+W). Reads project.json only, starts nothing.
if ($Action -eq "library") {
    $wd = "C:\Program Files (x86)\Steam\steamapps\common\wallpaper_engine"
    $wp = Get-Process wallpaper64, wallpaper32 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($wp -and $wp.Path) { $wd = Split-Path $wp.Path }
    $roots = @((Join-Path $wd "projects\myprojects"), (Join-Path $wd "projects\defaultprojects"),
        (Join-Path (Split-Path (Split-Path $wd)) "workshop\content\431960"))
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    foreach ($r in $roots) {
        if (-not (Test-Path -LiteralPath $r)) { continue }
        foreach ($d in Get-ChildItem -LiteralPath $r -Directory -ErrorAction SilentlyContinue) {
            $pj = Join-Path $d.FullName "project.json"
            if (-not (Test-Path -LiteralPath $pj)) { continue }
            try { $p = Get-Content -LiteralPath $pj -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
            $prev = if ($p.preview) { Join-Path $d.FullName $p.preview } else { "" }
            if ($prev -and -not (Test-Path -LiteralPath $prev)) { $prev = "" }
            $title = if ($p.title) { [string]$p.title } else { $d.Name }
            [pscustomobject]@{ file = $pj; preview = $prev; title = $title; type = [string]$p.type } | ConvertTo-Json -Compress
        }
    }
    exit 0
}
$dir = "C:\Program Files (x86)\Steam\steamapps\common\wallpaper_engine"
$p = Get-Process wallpaper64, wallpaper32 -ErrorAction SilentlyContinue | Select-Object -First 1
if ($p -and $p.Path) { $dir = Split-Path $p.Path }
elseif (-not (Test-Path $dir)) {
    # not running and not in the default library: look through every Steam library
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    $vdf = if ($steam) { Join-Path $steam 'steamapps\libraryfolders.vdf' } else { '' }
    if ($vdf -and (Test-Path $vdf)) {
        foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) {
            $d = ($m.Groups[1].Value -replace '\\\\', '\').TrimEnd('\') + '\steamapps\common\wallpaper_engine'
            if (Test-Path -LiteralPath $d -ErrorAction SilentlyContinue) { $dir = $d; break }   # a library on a missing drive is skipped
        }
    }
}
$exe = Join-Path $dir "wallpaper64.exe"
if (-not (Test-Path $exe)) { $exe = Join-Path $dir "wallpaper32.exe" }
if (-not (Test-Path $exe)) { exit 1 }
if ($Action -eq "pick") { if ($Target -and (Test-Path -LiteralPath $Target)) { & $exe -control openWallpaper -file $Target }; exit 0 }
if ($Action -ne "open") { & $exe -control $Action; exit 0 }
$cfg = Get-Content (Join-Path $dir "config.json") -Raw | ConvertFrom-Json
$users = @($cfg.PSObject.Properties | Sort-Object { if ($_.Name -eq $env:USERNAME) { 0 } else { 1 } })   # this Windows user first
foreach ($user in $users) {
    $sel = $user.Value.general.wallpaperconfig.selectedwallpapers
    if (-not $sel) { continue }
    foreach ($m in $sel.PSObject.Properties) {
        if ($m.Name -notmatch '^Monitor(\d+)$' -or -not $m.Value.file) { continue }
        & $exe -control openWallpaper -file $m.Value.file -monitor $Matches[1]
        Start-Sleep -Milliseconds 300
    }
    break
}
