# Aether Settings > Windows: the Windows Settings switches that have no engine call (animations, transparency,
# light/dark, accent title bars, mouse, keyboard, power plans, AetherWM window animations).
#   winsys.ps1 -Action get                    -> one JSON line with every value
#   winsys.ps1 -Action set -Key k -Value v    -> applies it, then prints the same JSON line
# It runs in its own process: SPIF_SENDCHANGE and the WM_SETTINGCHANGE broadcast wait on other apps, and that wait
# must never sit on the shell's UI thread (that froze Aether once - see appbar.cpp).
param([string]$Action = "get", [string]$Key = "", [string]$Value = "")
$ErrorActionPreference = "Stop"

Add-Type -Namespace AetherWin -Name Sys -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true)] public static extern bool SystemParametersInfo(uint a, uint u, ref int p, uint f);
[DllImport("user32.dll", SetLastError = true)] public static extern bool SystemParametersInfo(uint a, uint u, int[] p, uint f);
[DllImport("user32.dll", SetLastError = true)] public static extern bool SystemParametersInfo(uint a, uint u, IntPtr p, uint f);
[DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, UIntPtr w, string l, uint f, uint t, out UIntPtr r);
'@

$S = [AetherWin.Sys]
$SAVE = 3   # SPIF_UPDATEINIFILE | SPIF_SENDCHANGE
$personalize = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
$dwm = "HKCU:\Software\Microsoft\Windows\DWM"
$hyprConf = Join-Path $env:USERPROFILE ".config\hypr\hyprland.conf"
# the animations block of hyprland.conf and its "enabled" line (the block has no nested braces)
$animRx = '(?m)(^[ \t]*animations[ \t]*\{[^}]*?^[ \t]*enabled[ \t]*=[ \t]*)([^\s#]+)'

function Get-Spi([uint32]$a) { $v = 0; [void]$S::SystemParametersInfo($a, 0, [ref]$v, 0); return $v }
function Get-Reg($path, $name, $fallback) {
    try { return [int](Get-ItemPropertyValue -Path $path -Name $name) } catch { return $fallback }
}
function Set-Reg($path, $name, [int]$v) {
    if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
    Set-ItemProperty -Path $path -Name $name -Value $v -Type DWord
}
function Send-Change([string]$what) {
    $r = [UIntPtr]::Zero
    # HWND_BROADCAST, WM_SETTINGCHANGE, SMTO_ABORTIFHUNG, 2 s
    [void]$S::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, $what, 2, 2000, [ref]$r)
}
function On([string]$v) { return $v -eq "true" -or $v -eq "1" }

function Get-Plans {
    $out = @(); $active = ""
    foreach ($line in (powercfg /list)) {
        if ($line -match '([0-9a-fA-F-]{36})\s+\((.+)\)(\s*\*)?\s*$') {
            $out += [pscustomobject]@{ guid = $Matches[1]; name = $Matches[2] }
            if ($Matches[3]) { $active = $Matches[1] }
        }
    }
    return @{ plans = $out; active = $active }
}

function Get-WmAnims {
    if (-not (Test-Path -LiteralPath $hyprConf)) { return $null }
    $m = [regex]::Match([IO.File]::ReadAllText($hyprConf), $animRx)
    if (-not $m.Success) { return $true }   # Hyprland's default
    return @("yes", "true", "1", "on") -contains $m.Groups[2].Value.ToLower()
}

function Set-WmAnims([bool]$on) {
    if (-not (Test-Path -LiteralPath $hyprConf)) { return }
    $text = [IO.File]::ReadAllText($hyprConf)
    $word = if ($on) { "yes" } else { "no" }
    if ([regex]::IsMatch($text, $animRx)) {
        $text = ([regex]$animRx).Replace($text, { param($m) $m.Groups[1].Value + $word }, 1)
    } elseif ([regex]::IsMatch($text, '(?m)^[ \t]*animations[ \t]*\{')) {
        $text = ([regex]'(?m)^([ \t]*animations[ \t]*\{)').Replace($text, { param($m) $m.Groups[1].Value + "`n    enabled = $word" }, 1)
    } else {
        $text += "`nanimations {`n    enabled = $word`n}`n"
    }
    [IO.File]::WriteAllText($hyprConf, $text, (New-Object Text.UTF8Encoding($false)))
}

function Get-All {
    $mouse = New-Object int[] 3
    [void]$S::SystemParametersInfo(0x0003, 0, $mouse, 0)      # SPI_GETMOUSE: thresholds + acceleration
    $anim = @(8, 0)
    [void]$S::SystemParametersInfo(0x0048, 8, $anim, 0)       # SPI_GETANIMATION: ANIMATIONINFO { cbSize, iMinAnimate }
    $p = Get-Plans
    return [ordered]@{
        ok = $true
        animations = (Get-Spi 0x1042) -ne 0                    # SPI_GETCLIENTAREAANIMATION ("Animation effects")
        minAnimate = $anim[1] -ne 0
        transparency = (Get-Reg $personalize "EnableTransparency" 1) -ne 0
        appsLight = (Get-Reg $personalize "AppsUseLightTheme" 1) -ne 0
        systemLight = (Get-Reg $personalize "SystemUsesLightTheme" 0) -ne 0
        accentTitlebars = (Get-Reg $dwm "ColorPrevalence" 0) -ne 0
        mouseSpeed = Get-Spi 0x0070                            # SPI_GETMOUSESPEED, 1-20
        precision = $mouse[2] -ne 0
        wheelLines = Get-Spi 0x0068                            # SPI_GETWHEELSCROLLLINES
        swapButtons = $S::GetSystemMetrics(23) -ne 0           # SM_SWAPBUTTON
        kbDelay = Get-Spi 0x0016                               # SPI_GETKEYBOARDDELAY, 0-3
        kbSpeed = Get-Spi 0x000A                               # SPI_GETKEYBOARDSPEED, 0-31
        plans = @($p.plans)
        activePlan = $p.active
        wmAnimations = Get-WmAnims
    }
}

# "open": a page of Windows' Settings app; when that app can't start (debloated Windows, the built-in
# Administrator: 0x80040900), the classic panel that does the same job. Only pages from this list.
$classic = @{
    "ms-settings:sound" = @("rundll32.exe", "shell32.dll,Control_RunDLL mmsys.cpl"); "ms-settings:display" = @("rundll32.exe", "shell32.dll,Control_RunDLL desk.cpl")
    "ms-settings:powersleep" = @("rundll32.exe", "shell32.dll,Control_RunDLL powercfg.cpl"); "ms-settings:devices-touchpad" = @("rundll32.exe", "shell32.dll,Control_RunDLL main.cpl")
    "ms-settings:typing" = @("rundll32.exe", "shell32.dll,Control_RunDLL main.cpl,@1"); "ms-settings:network" = @("rundll32.exe", "shell32.dll,Control_RunDLL ncpa.cpl")
    "ms-settings:appsfeatures" = @("rundll32.exe", "shell32.dll,Control_RunDLL appwiz.cpl"); "ms-settings:dateandtime" = @("rundll32.exe", "shell32.dll,Control_RunDLL timedate.cpl")
    "ms-settings:easeofaccess" = @("rundll32.exe", "shell32.dll,Control_RunDLL access.cpl"); "ms-settings:signinoptions" = @("netplwiz.exe", "")
    "ms-settings:startupapps" = @("taskmgr.exe", "/0 /startup"); "ms-settings:storagesense" = @("cleanmgr.exe", "")
    "ms-settings:about" = @("msinfo32.exe", "")
    "ms-settings:personalization" = $null; "ms-settings:defaultapps" = $null; "ms-settings:bluetooth" = $null
    "ms-settings:notifications" = $null; "ms-settings:gaming-gamemode" = $null; "ms-settings:privacy" = $null; "ms-settings:windowsupdate" = $null
}
if ($Action -eq "open") {
    if (-not $classic.ContainsKey($Key)) { [ordered]@{ ok = $false; error = "not a page Aether opens: $Key" } | ConvertTo-Json -Compress; exit }
    # the Settings app needs a desktop shell (Explorer); with none registered its start fails only after ~60 s
    # Launch through Explorer: it owns the COM classes the Settings app needs, so this works even while
    # Aether is the shell (a bare Start-Process of ms-settings: shows "Class not registered" then).
    try {
        $p = Start-Process "explorer.exe" -ArgumentList $Key -PassThru -ErrorAction Stop
        $shown = $false
        for ($i = 0; $i -lt 25 -and -not $shown -and -not $p.HasExited; $i++) {
            Start-Sleep -Milliseconds 200
            $p.Refresh()
            if ($p.MainWindowHandle -ne 0) { $shown = $true }
        }
        if ($shown -or -not $p.HasExited) {
            [ordered]@{ ok = $true; opened = $Key } | ConvertTo-Json -Compress; exit
        }
    } catch { }
    # fall back to the classic panel below (if there is one)
    $c = $classic[$Key]
    $noShell = "Windows' Settings app and its classic panels can't open while Aether is your desktop shell (they need Explorer). Use the tabs here."
    if (-not $c) { [ordered]@{ ok = $false; error = $noShell } | ConvertTo-Json -Compress; exit }
    try {
        $p = if ($c[1]) { Start-Process $c[0] -ArgumentList $c[1] -PassThru -ErrorAction Stop } else { Start-Process $c[0] -PassThru -ErrorAction Stop }
        $shown = $false
        for ($i = 0; $i -lt 25 -and -not $shown -and -not $p.HasExited; $i++) {
            Start-Sleep -Milliseconds 200
            $p.Refresh()
            if ($p.MainWindowHandle -ne 0) { $shown = $true }
        }
        if ($shown) {
            [ordered]@{ ok = $true; opened = "$($c[0]) $($c[1])".Trim() } | ConvertTo-Json -Compress
        } else {
            # no window after 5 s: the panel is stuck waiting for Explorer. Don't leave it behind.
            if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
            [ordered]@{ ok = $false; error = $noShell } | ConvertTo-Json -Compress
        }
    } catch { [ordered]@{ ok = $false; error = "$($_.Exception.Message)" } | ConvertTo-Json -Compress }
    exit
}

try {
    if ($Action -eq "set") {
        $b = On $Value
        switch ($Key) {
            "animations" {
                [void]$S::SystemParametersInfo(0x1043, 0, [IntPtr][int]$b, $SAVE)   # SPI_SETCLIENTAREAANIMATION
                [void]$S::SystemParametersInfo(0x0049, 8, [int[]]@(8, [int]$b), $SAVE) # SPI_SETANIMATION (minimise/restore)
            }
            "transparency" { Set-Reg $personalize "EnableTransparency" ([int]$b); Send-Change "ImmersiveColorSet" }
            "appsLight" { Set-Reg $personalize "AppsUseLightTheme" ([int]$b); Send-Change "ImmersiveColorSet" }
            "systemLight" { Set-Reg $personalize "SystemUsesLightTheme" ([int]$b); Send-Change "ImmersiveColorSet" }
            "accentTitlebars" { Set-Reg $dwm "ColorPrevalence" ([int]$b); Send-Change "ImmersiveColorSet" }
            "mouseSpeed" { [void]$S::SystemParametersInfo(0x0071, 0, [IntPtr][int][Math]::Max(1, [Math]::Min(20, [int]$Value)), $SAVE) }
            "precision" {
                $m = if ($b) { [int[]]@(6, 10, 1) } else { [int[]]@(0, 0, 0) }
                [void]$S::SystemParametersInfo(0x0004, 0, $m, $SAVE)                # SPI_SETMOUSE
            }
            "wheelLines" { [void]$S::SystemParametersInfo(0x0069, [uint32][Math]::Max(1, [Math]::Min(100, [int]$Value)), [IntPtr]::Zero, $SAVE) }
            "swapButtons" { [void]$S::SystemParametersInfo(0x0021, [uint32][int]$b, [IntPtr]::Zero, $SAVE) }  # SPI_SETMOUSEBUTTONSWAP
            "kbDelay" { [void]$S::SystemParametersInfo(0x0017, [uint32][Math]::Max(0, [Math]::Min(3, [int]$Value)), [IntPtr]::Zero, $SAVE) }
            "kbSpeed" { [void]$S::SystemParametersInfo(0x000B, [uint32][Math]::Max(0, [Math]::Min(31, [int]$Value)), [IntPtr]::Zero, $SAVE) }
            "activePlan" { if ($Value -match '^[0-9a-fA-F-]{36}$') { powercfg /setactive $Value | Out-Null } }
            "wmAnimations" { Set-WmAnims $b }
            default { throw "unknown setting: $Key" }
        }
    }
    Get-All | ConvertTo-Json -Compress -Depth 4
} catch {
    [ordered]@{ ok = $false; error = "$($_.Exception.Message)" } | ConvertTo-Json -Compress
}
