# Aether Settings > Windows > Sound: a real photo of each audio device (headset, mic, speakers).
#   -Names  base64 of a UTF-8 JSON array of device labels, e.g. "Headset Earphone (G435 Wireless Gaming Headset)"
#   -Online 0 = only your own pictures and the cache (no network)
# Prints one JSON line: { "ok": true, "pics": { "<label>": "C:/.../file.jpg" | "" } }  ("" = use the icon)
#
# Order for each device:
#   1. your own picture: %LOCALAPPDATA%\Aether\device-pics\<model>.png|jpg|jpeg|webp
#   2. a photo found before (cache, named by a hash of the model)
#   3. a Wikimedia Commons photo search for "<vendor> <model>" (only when -Online 1), saved to the cache; a result
#      counts only when its title or address names the model, so an unrelated picture is never shown
# Windows keeps no local device photos when its metadata cache is empty, which is why the search exists.
# Commons does not have every model: a device it lacks shows its Linux (Adwaita) icon.
# Built-in, generic and virtual devices (Realtek, HDMI, ROOT\ software devices) get the icon, never a search.
param([string]$Names = "", [int]$Online = 1)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

function Out-Json($o) { [Console]::Out.WriteLine(($o | ConvertTo-Json -Compress -Depth 4)) }

try {
    $labels = @()
    # PowerShell 5.1 hands back a JSON array as one item: unroll it
    if ($Names) { $labels = @(ConvertFrom-Json ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Names))) | ForEach-Object { $_ }) }
} catch { Out-Json @{ ok = $false; error = "bad device list" }; exit 0 }

$dir = Join-Path $env:LOCALAPPDATA "Aether\device-pics"
New-Item -ItemType Directory -Force -Path $dir | Out-Null

$generic = 'realtek|high definition|\bhd audio\b|\bamd\b|intel|nvidia|hdmi|displayport|virtual|vb-audio|voicemeeter|steam streaming|stereo mix|digital audio|s/pdif|spdif|microsoft|generic|usb audio device|usb pnp|default|wave ?link|cable (in|out)put|line \d'
$vendors = @{ "046D" = "Logitech"; "1532" = "Razer"; "1B1C" = "Corsair"; "0951" = "HyperX"; "03F0" = "HyperX"; "1038" = "SteelSeries";
    "054C" = "Sony"; "045E" = "Microsoft"; "041E" = "Creative"; "1395" = "EPOS Sennheiser"; "0B05" = "ASUS"; "17EF" = "Lenovo";
    "05AC" = "Apple"; "0B0E" = "Jabra"; "047F" = "Plantronics"; "2F12" = "Turtle Beach"; "10F5" = "Turtle Beach"; "0D8C" = "";
    "1235" = "Focusrite"; "0582" = "Roland"; "194F" = "PreSonus"; "2708" = "Audient"; "17A0" = "Samson"; "0A12" = "" }

function Get-Model([string]$label) {
    $m = [regex]::Match($label, '\(([^()]+)\)\s*$')
    $model = if ($m.Success) { $m.Groups[1].Value } else { $label }
    # "Echo Dot-2E9": Bluetooth names end in a short hex id that no shop lists
    return (($model -replace '^\d+\s*-\s*', '') -replace '-[0-9A-F]{3,4}$', '').Trim()
}
function Get-SafeName([string]$s) { return ($s -replace '[\\/:*?"<>|]', '_').Trim() }
function Get-Hash([string]$s) {
    $sha = [Security.Cryptography.SHA1]::Create()
    return (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($s.ToLowerInvariant())) | ForEach-Object { $_.ToString("x2") }) -join "").Substring(0, 16)
}
function Test-Image([byte[]]$b) {
    if ($b.Length -lt 12) { return "" }
    if ($b[0] -eq 0xFF -and $b[1] -eq 0xD8) { return "jpg" }
    if ($b[0] -eq 0x89 -and $b[1] -eq 0x50 -and $b[2] -eq 0x4E -and $b[3] -eq 0x47) { return "png" }
    if ($b[0] -eq 0x52 -and $b[1] -eq 0x49 -and $b[8] -eq 0x57 -and $b[9] -eq 0x45 -and $b[10] -eq 0x42 -and $b[11] -eq 0x50) { return "webp" }
    return ""
}

$pnp = $null   # read once, only when a search is needed
function Get-Vendor([string]$model) {
    if ($null -eq $script:pnp) {
        try { $script:pnp = @(Get-CimInstance Win32_PnPEntity -Filter "PNPClass='MEDIA'" | Select-Object Name, DeviceID) } catch { $script:pnp = @() }
    }
    $dev = $script:pnp | Where-Object { $_.Name -eq $model } | Select-Object -First 1
    if ($dev) {
        if ($dev.DeviceID -like "ROOT\*" -or $dev.DeviceID -like "SWD\*") { return $null }   # a software (virtual) device
        $v = [regex]::Match($dev.DeviceID, 'VID_([0-9A-F]{4})')
        if ($v.Success -and $vendors.ContainsKey($v.Groups[1].Value)) { return $vendors[$v.Groups[1].Value] }
    }
    return ""
}

$ua = "AetherSettings/1.0 (device pictures)"   # Wikimedia asks scripts for their own name, no browser disguise
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

function Get-Norm([string]$s) { return ($s.ToLowerInvariant() -replace '[^a-z0-9]', '') }
# the words a right result must mention: the ones with a digit (G435, WH-1000XM4), else every non-generic word
function Get-Keys([string]$model) {
    $words = @($model -split '[\s/,]+' | Where-Object { $_ })
    $num = @($words | Where-Object { $_ -match '\d' -and $_ -match '[A-Za-z]' } | ForEach-Object { Get-Norm $_ } | Where-Object { $_.Length -ge 3 })
    if ($num.Count) { return $num }
    $plain = 'wireless|wired|gaming|headset|headphones?|earphones?|microphone|mic|usb|audio|speakers?|stereo|bluetooth|hands-free|the|and|for|with'
    return @($words | Where-Object { $_ -notmatch "^($plain)$" } | ForEach-Object { Get-Norm $_ } | Where-Object { $_.Length -ge 2 })
}
function Find-Photo([string]$query, [string]$model, [string]$dest) {
    # returns the saved path, "" when no result was the device, $null when the network failed
    # Wikimedia Commons' public API (free, no key): file search, with a 256 px thumbnail of each hit
    $keys = @(Get-Keys $model)
    if (-not $keys.Count) { return "" }
    try {
        $u = "https://commons.wikimedia.org/w/api.php?action=query&format=json&generator=search&gsrnamespace=6&gsrlimit=15" +
            "&prop=imageinfo&iiprop=url|mime&iiurlwidth=256&gsrsearch=" + [Uri]::EscapeDataString($query)
        $res = Invoke-RestMethod -Uri $u -UserAgent $ua -TimeoutSec 10
    } catch { return $null }
    $urls = New-Object System.Collections.Generic.List[string]
    $pages = @()
    if ($res.query -and $res.query.pages) { $pages = @($res.query.pages.PSObject.Properties | ForEach-Object { $_.Value } | Sort-Object { [int]$_.index }) }
    foreach ($p in $pages) {
        $title = [string]$p.title
        if ($title -match 'board|cover removed|teardown|disassembl|inside|pcb|logo|\.svg$|\.pdf$|\.tiff?$') { continue }
        $hay = Get-Norm $title
        $ok = $true
        foreach ($k in $keys) { if (-not $hay.Contains($k)) { $ok = $false; break } }
        if (-not $ok) { continue }
        $ii = @($p.imageinfo)[0]
        if ($ii -and $ii.thumburl -match '^https://') { $urls.Add([string]$ii.thumburl) }
        if ($urls.Count -ge 3) { break }
    }
    foreach ($url in $urls) {
        try {
            $r = Invoke-WebRequest -Uri $url -UserAgent $ua -UseBasicParsing -TimeoutSec 10 -MaximumRedirection 3
            $bytes = [byte[]]$r.Content
            if ($bytes.Length -gt 4MB) { continue }
            $ext = Test-Image $bytes
            if (-not $ext) { continue }
            $path = "$dest.$ext"
            [IO.File]::WriteAllBytes($path, $bytes)
            return $path
        } catch { continue }
    }
    return ""
}

$pics = @{}
foreach ($label in $labels) {
    $label = [string]$label
    if ($pics.ContainsKey($label)) { continue }
    $pics[$label] = ""
    $model = Get-Model $label
    $safe = Get-SafeName $model
    if (-not $safe) { continue }

    # 1. the user's own picture
    $own = @("png", "jpg", "jpeg", "webp") | ForEach-Object { Join-Path $dir "$safe.$_" } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($own) { $pics[$label] = $own -replace '\\', '/'; continue }

    if ($model -notmatch '[A-Za-z]' -or $model.Length -lt 3 -or $model -match $generic) { continue }

    # 2. the cache
    $base = Join-Path $dir ("p-" + (Get-Hash $model))
    $hit = @("jpg", "png", "webp") | ForEach-Object { "$base.$_" } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($hit) { $pics[$label] = $hit -replace '\\', '/'; continue }
    $miss = "$base.none"
    if ((Test-Path -LiteralPath $miss) -and ((Get-Date) - (Get-Item -LiteralPath $miss).LastWriteTime).TotalDays -lt 1) { continue }
    if ($Online -ne 1) { continue }

    # 3. search
    $vendor = Get-Vendor $model
    if ($null -eq $vendor) { continue }
    $query = if ($vendor -and $model -notmatch [regex]::Escape($vendor)) { "$vendor $model" } else { $model }
    $found = Find-Photo $query $model $base
    if ($null -eq $found) { continue }                    # offline: try again next time
    if ($found -eq "") { Set-Content -LiteralPath $miss -Value $query; continue }
    $pics[$label] = $found -replace '\\', '/'
}
Out-Json @{ ok = $true; pics = $pics }
