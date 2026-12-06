# aether-config: share your rice as one .aether file, and try a friend's without losing your own.
#
#   aether-config export [file.aether] [-Name "my rice"] [-Author "me"] [-NoMedia]
#   aether-config try <file.aether>     back up your config, then put theirs on (try as many as you like)
#   aether-config revert                put your own config back, exactly as it was before the first try
#   aether-config keep                  keep what you are trying (your old config stays saved, see `saved`)
#   aether-config apply <file.aether>   try + keep in one go
#   aether-config info <file.aether>    what is inside a bundle
#   aether-config status                are you trying something right now?
#   aether-config saved                 your saved configs; `aether-config restore <name>` puts one back
#   aether-config register              double-clicking a .aether file tries it
#
# A .aether file is a zip: manifest.json + the config folders below + the wallpaper. Machine-only and personal
# things never go in (the WM's install path, your PIN, your display name, weather location, folder paths).
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Command = 'help',
    [Parameter(Position = 1)][string]$Target,
    [string]$Name,
    [string]$Author,
    [switch]$NoMedia,
    [switch]$NoReload
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

# AETHER_CONFIG_ROOT: a stand-in home (tests); the real ~/.config and %APPDATA% otherwise
$Root = $env:AETHER_CONFIG_ROOT
$Cfg = if ($Root) { Join-Path $Root '.config' } else { Join-Path $HOME '.config' }
$AppData = if ($Root) { Join-Path $Root 'AppData' } else { $env:APPDATA }
$Home2 = Join-Path $Cfg 'aether-bundles'          # our own state: saved configs, extracted media, the active try
$SavedDir = Join-Path $Home2 'saved'
$MediaDir = Join-Path $Home2 'media'
$ActiveFile = Join-Path $Home2 'active-try.json'
$Format = 1

# Every part of a rice the bundle carries. dir: the whole folder (minus backups); json: only its top-level *.json.
function Get-Slots {
    $slots = @(
        @{ id = 'caelestia'; path = (Join-Path $Cfg 'caelestia'); kind = 'json' }
        @{ id = 'hypr'; path = (Join-Path $Cfg 'hypr'); kind = 'dir' }
        @{ id = 'aetherwm'; path = (Join-Path $Cfg 'aetherwm'); kind = 'dir' }
        @{ id = 'niri'; path = (Join-Path $Cfg 'niri'); kind = 'dir' }
        @{ id = 'alacritty'; path = (Join-Path $AppData 'alacritty'); kind = 'dir' }
        @{ id = 'fastfetch'; path = (Join-Path $Cfg 'fastfetch'); kind = 'dir' }
        @{ id = 'cava'; path = (Join-Path $Cfg 'cava'); kind = 'dir' }
        @{ id = 'tacky-borders'; path = (Join-Path $Cfg 'tacky-borders'); kind = 'dir' }
        @{ id = 'starship'; path = (Join-Path $Cfg 'starship.toml'); kind = 'file' }
    )
    # the shell's own settings folder (~/.config/sekaipop for SekaiPop...), when it has one
    $shell = (Read-Json (Join-Path $Cfg 'caelestia\windows.json')).shellConfig
    if ($shell -and $shell -match '^[\w.-]+$') {
        $p = Join-Path $Cfg $shell.ToLowerInvariant()
        if (Test-Path $p -PathType Container) { $slots += @{ id = "shell-$($shell.ToLowerInvariant())"; path = $p; kind = 'dir' } }
    }
    $slots
}

# backups and leftovers: never shared, and never touched by apply
$SkipName = '\.before-|\.bak$|\.backup|\.good|\.reset-defaults|\.prev$|~$|\.log$|\.tmp$'
$MaxFile = 8MB
$MaxMedia = 80MB

# windows.json keys that only make sense on this PC, or are personal
$MachineKeys = @('komorebi', 'whkd', 'pinHash', 'pinSalt', 'displayName', 'weLastFile', 'weLastPickAt', 'setupPending',
    'configIntroShown', 'runAsAdmin', 'lockOnStart', 'distroWallpaper', 'riceBackground', 'splashBackground')
# windows.json keys whose value is a picture/video: the file travels in the bundle
$MediaKeys = @('distroWallpaper', 'riceBackground', 'splashBackground')
# other files: personal keys to blank
$Scrub = @{ 'services.json' = @('weatherLocation') }
# not shared at all: folder paths on this PC
$SkipJson = @('paths.json', 'windows.json')

# (works in Windows PowerShell 5.1 too: friends may not have pwsh. UTF-8 without a BOM - Qt's JSON reader wants that)
$Utf8 = New-Object Text.UTF8Encoding $false
function Read-Text([string]$path) { [IO.File]::ReadAllText([IO.Path]::GetFullPath($path), $Utf8) }
# JSON text -> an ordered dictionary of its top-level keys (the values stay as ConvertFrom-Json made them)
function ConvertTo-Dict([string]$text) {
    $d = [ordered]@{}
    if (-not $text) { return $d }
    try { $o = $text | ConvertFrom-Json } catch { return $d }
    if ($o) { foreach ($p in $o.PSObject.Properties) { $d[$p.Name] = $p.Value } }
    $d
}
function Read-Json([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return [ordered]@{} }
    ConvertTo-Dict (Read-Text $path)
}
function Read-JsonObject([string]$path) { if (Test-Path -LiteralPath $path) { Read-Text $path | ConvertFrom-Json } }
function Write-JsonFile([string]$path, $obj) {
    $tmp = "$path.aether-tmp"
    [IO.File]::WriteAllText([IO.Path]::GetFullPath($tmp), ($obj | ConvertTo-Json -Depth 64), $Utf8)
    Move-Item -LiteralPath $tmp $path -Force
}
function Get-RelPath([string]$root, [string]$full) {
    $root = [IO.Path]::GetFullPath($root).TrimEnd('\') + '\'
    $full.Substring($root.Length).Replace('\', '/')
}

# the files of a slot that a bundle carries / apply replaces (relative paths, forward slashes)
function Get-SlotFiles($slot) {
    $p = $slot.path
    switch ($slot.kind) {
        'file' { if (Test-Path $p -PathType Leaf) { , @('') } else { , @() } }
        'json' {
            if (-not (Test-Path $p)) { return , @() }
            , @(Get-ChildItem $p -File -Filter *.json | Where-Object { $_.Name -notmatch $SkipName } | ForEach-Object Name)
        }
        'dir' {
            if (-not (Test-Path $p)) { return , @() }
            , @(Get-ChildItem $p -File -Recurse | Where-Object { $_.Name -notmatch $SkipName -and $_.Length -le $MaxFile } |
                ForEach-Object { Get-RelPath $p $_.FullName })
        }
    }
}
function Join-Slot($slot, [string]$rel) { if ($rel) { Join-Path $slot.path $rel } else { $slot.path } }

function Add-ZipBytes($zip, [string]$entry, [byte[]]$bytes) {
    $e = $zip.CreateEntry($entry, [IO.Compression.CompressionLevel]::Optimal)
    $s = $e.Open(); try { $s.Write($bytes, 0, $bytes.Length) } finally { $s.Dispose() }
}
function Add-ZipText($zip, [string]$entry, [string]$text) { Add-ZipBytes $zip $entry ([Text.Encoding]::UTF8.GetBytes($text)) }
function Read-ZipText($zip, [string]$entry) {
    $e = $zip.GetEntry($entry); if (-not $e) { return $null }
    $r = [IO.StreamReader]::new($e.Open()); try { $r.ReadToEnd() } finally { $r.Dispose() }
}

# ------------------------------------------------------------------------------------------------ export
function Export-Bundle([string]$out) {
    $win = Read-Json (Join-Path $Cfg 'caelestia\windows.json')
    if (-not $Name) { $Name = if ($win.shellConfig) { "$($win.shellConfig) rice" } else { 'my Aether rice' } }
    if (-not $out) { $out = Join-Path ([Environment]::GetFolderPath('Desktop')) (($Name -replace '[^\w.-]+', '-') + '.aether') }
    if ($out -notmatch '\.aether$') { $out += '.aether' }
    $out = [IO.Path]::GetFullPath($out)
    if (Test-Path $out) { Remove-Item $out -Force }

    $manifest = [ordered]@{ format = $Format; name = $Name; author = $Author; created = (Get-Date).ToString('s'); slots = @(); media = @{}; shell = $win.shellConfig }
    $zip = [IO.Compression.ZipFile]::Open($out, 'Create')
    try {
        foreach ($slot in Get-Slots) {
            $files = Get-SlotFiles $slot
            $sent = @()
            foreach ($rel in $files) {
                $src = Join-Slot $slot $rel
                if ($slot.id -eq 'caelestia' -and $rel -in $SkipJson) { continue }
                $entry = "slots/$($slot.id)/" + $(if ($rel) { $rel } else { Split-Path $slot.path -Leaf })
                if ($slot.id -eq 'caelestia' -and $Scrub.ContainsKey($rel)) {
                    $j = Read-Json $src; foreach ($k in $Scrub[$rel]) { if ($j.Contains($k)) { $j[$k] = '' } }
                    Add-ZipText $zip $entry ($j | ConvertTo-Json -Depth 64)
                } else {
                    Add-ZipBytes $zip $entry ([IO.File]::ReadAllBytes($src))
                }
                $sent += $rel
            }
            if ($sent.Count) { $manifest.slots += [ordered]@{ id = $slot.id; kind = $slot.kind; files = $sent } }
        }
        # windows.json: the look, without what belongs to this PC
        $look = [ordered]@{}
        foreach ($k in $win.Keys) { if ($k -notin $MachineKeys) { $look[$k] = $win[$k] } }
        Add-ZipText $zip 'windows.json' ($look | ConvertTo-Json -Depth 64)
        if (-not $NoMedia) {
            foreach ($k in $MediaKeys) {
                $v = [string]$win[$k]
                if (-not $v -or -not (Test-Path $v -PathType Leaf)) { continue }
                if ((Get-Item $v).Length -gt $MaxMedia) { Write-Warning "$k ($v) is over $($MaxMedia / 1MB) MB: left out"; continue }
                $entry = "media/$k" + [IO.Path]::GetExtension($v)
                Add-ZipBytes $zip $entry ([IO.File]::ReadAllBytes($v))
                $manifest.media[$k] = $entry
            }
        }
        Add-ZipText $zip 'manifest.json' ($manifest | ConvertTo-Json -Depth 8)
    } finally { $zip.Dispose() }
    $size = (Get-Item $out).Length / 1MB
    "exported '$Name' -> $out  ({0:N1} MB, {1} parts{2})" -f $size, $manifest.slots.Count, $(if ($manifest.media.Count) { ", wallpaper included" } else { '' })
    "send it to a friend: they run  aether-config try `"$(Split-Path $out -Leaf)`"  (or double-click it), and  aether-config revert  to go back."
}

# ------------------------------------------------------------------------------------------------ snapshot / restore
function Save-Current([string]$why, $manifest) {
    $stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
    $dir = Join-Path $SavedDir $stamp
    New-Item -ItemType Directory -Force $dir | Out-Null
    $index = [ordered]@{ created = (Get-Date).ToString('s'); why = $why; slots = @() }
    # plus the folders the bundle will write that this PC does not have a slot for (another shell's settings):
    # recorded as "did not exist" so a revert takes them away again
    $all = @(Get-Slots)
    if ($manifest) {
        foreach ($ms in $manifest.slots) {
            if ($ms.id -match '^shell-[\w.-]+$' -and -not ($all | Where-Object { $_.id -eq $ms.id })) {
                $all += @{ id = $ms.id; path = (Join-Path $Cfg ($ms.id -replace '^shell-', '')); kind = 'dir' }
            }
        }
    }
    foreach ($slot in $all) {
        $files = Get-SlotFiles $slot
        $exists = Test-Path $slot.path
        foreach ($rel in $files) {
            $dst = Join-Path $dir ("slots/$($slot.id)/" + $(if ($rel) { $rel } else { Split-Path $slot.path -Leaf }))
            New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
            Copy-Item -LiteralPath (Join-Slot $slot $rel) $dst -Force
        }
        $index.slots += [ordered]@{ id = $slot.id; path = $slot.path; kind = $slot.kind; existed = $exists; files = $files }
    }
    # windows.json in full (machine keys included): this is the user's own
    $wj = Join-Path $Cfg 'caelestia\windows.json'
    if (Test-Path $wj) { Copy-Item $wj (Join-Path $dir 'windows.json') -Force }
    Write-JsonFile (Join-Path $dir 'index.json') $index
    $dir
}

function Restore-Saved([string]$dir) {
    $index = Read-JsonObject (Join-Path $dir 'index.json')
    foreach ($s in $index.slots) {
        $slot = @{ id = $s.id; path = $s.path; kind = $s.kind }
        # take off what is there now (only the kind of files a bundle replaces), then put the saved files back
        foreach ($rel in (Get-SlotFiles $slot)) { Remove-Item -LiteralPath (Join-Slot $slot $rel) -Force -ErrorAction SilentlyContinue }
        foreach ($rel in @($s.files)) {
            $src = Join-Path $dir ("slots/$($s.id)/" + $(if ($rel) { $rel } else { Split-Path $s.path -Leaf }))
            $dst = Join-Slot $slot $rel
            New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
            Copy-Item -LiteralPath $src $dst -Force
        }
        # a folder the try made (it was not there before): gone again once it holds no files
        if (-not $s.existed -and $s.kind -ne 'file' -and (Test-Path $s.path) -and
            -not (Get-ChildItem $s.path -Recurse -Force -File | Select-Object -First 1)) {
            Remove-Item $s.path -Recurse -Force
        }
    }
    $wj = Join-Path $dir 'windows.json'
    if (Test-Path $wj) { Copy-Item $wj (Join-Path $Cfg 'caelestia\windows.json') -Force }
}

# ------------------------------------------------------------------------------------------------ apply
function Open-Bundle([string]$file) {
    if (-not $file) { throw 'which .aether file?' }
    $file = [IO.Path]::GetFullPath($file)
    if (-not (Test-Path $file)) { throw "no such file: $file" }
    $zip = [IO.Compression.ZipFile]::OpenRead($file)
    $m = Read-ZipText $zip 'manifest.json'
    if (-not $m) { $zip.Dispose(); throw "$file is not an .aether bundle (no manifest.json)" }
    $manifest = $m | ConvertFrom-Json
    if ($manifest.format -gt $Format) { $zip.Dispose(); throw "this bundle needs a newer aether-config (format $($manifest.format))" }
    @{ zip = $zip; manifest = $manifest; file = $file }
}

function Install-Bundle($b) {
    $zip = $b.zip; $manifest = $b.manifest
    $slots = @{}; foreach ($s in Get-Slots) { $slots[$s.id] = $s }
    foreach ($ms in $manifest.slots) {
        # a slot this PC does not know (another shell's folder): ~/.config/<name>
        $slot = $slots[$ms.id]
        if (-not $slot) {
            if ($ms.id -notmatch '^shell-[\w.-]+$') { continue }
            $slot = @{ id = $ms.id; path = (Join-Path $Cfg ($ms.id -replace '^shell-', '')); kind = 'dir' }
        }
        # replace: the files of this kind go, the bundle's come in (backups and other files stay)
        foreach ($rel in (Get-SlotFiles $slot)) {
            if ($slot.id -eq 'caelestia' -and $rel -in $SkipJson) { continue }
            Remove-Item -LiteralPath (Join-Slot $slot $rel) -Force -ErrorAction SilentlyContinue
        }
        foreach ($rel in @($ms.files)) {
            if ($rel -match '(^|[\\/])\.\.([\\/]|$)' -or [IO.Path]::IsPathRooted($rel)) { continue }   # stay inside the slot
            $entry = $zip.GetEntry("slots/$($ms.id)/" + $(if ($rel) { $rel } else { Split-Path $slot.path -Leaf }))
            if (-not $entry) { continue }
            $dst = Join-Slot $slot $rel
            New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dst, $true)
        }
    }
    # windows.json: theirs over ours, keeping what belongs to this PC
    $wj = Join-Path $Cfg 'caelestia\windows.json'
    $mine = Read-Json $wj
    $theirs = ConvertTo-Dict (Read-ZipText $zip 'windows.json')
    if ($theirs.Count) {
        foreach ($k in $theirs.Keys) { if ($k -notin $MachineKeys) { $mine[$k] = $theirs[$k] } }
    }
    # their shell may not be installed here: keep ours then
    if ($theirs['shellConfig']) {
        $qs = Join-Path $Cfg "quickshell\$($theirs['shellConfig'])"
        if (-not (Test-Path $qs) -and $theirs['shellConfig'] -notin @('aether', 'caelestia')) {
            Write-Warning "their shell '$($theirs['shellConfig'])' is not installed here: keeping yours (get it from the Aether store)"
            $last = (Read-Json (Join-Path $Home2 'last-shell.json'))['shellConfig']
            if ($last) { $mine['shellConfig'] = $last }
        }
    }
    # their wallpaper / background video
    $mediaOut = Join-Path $MediaDir (($manifest.name -replace '[^\w.-]+', '-').Trim('-'))
    foreach ($p in $manifest.media.PSObject.Properties) {
        $entry = $zip.GetEntry($p.Value); if (-not $entry) { continue }
        New-Item -ItemType Directory -Force $mediaOut | Out-Null
        $dst = Join-Path $mediaOut ([IO.Path]::GetFileName($p.Value))
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dst, $true)
        $mine[$p.Name] = $dst.Replace('\', '/')
    }
    if (-not $mine['komorebi']) { Write-Warning 'windows.json had no WM path before the try: left as it was' }
    Write-JsonFile $wj $mine
}

function Invoke-Reload {
    if ($NoReload) { return }
    # the WM re-reads hyprland.conf; the shell picks windows.json up itself, a restart shows everything
    $hyprctl = Get-Command hyprctl -ErrorAction SilentlyContinue
    if (-not $hyprctl) {
        $qsw = Get-Process qsw -ErrorAction SilentlyContinue | Where-Object Path | Select-Object -First 1
        if ($qsw) { $c = Join-Path (Split-Path $qsw.Path) 'hyprctl.exe'; if (Test-Path $c) { $hyprctl = $c } }
    }
    if ($hyprctl) { & $hyprctl reload *> $null }
    $qsw = Get-Process qsw -ErrorAction SilentlyContinue | Where-Object Path | Select-Object -First 1
    $launcher = if ($qsw) { Join-Path (Split-Path (Split-Path $qsw.Path)) 'Caelestia.exe' }
    if ($launcher -and (Test-Path $launcher)) {
        # through WMI: the shell must not belong to this console (it would end with it)
        Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = "`"$launcher`" --restart"; CurrentDirectory = (Split-Path $launcher) } | Out-Null
        'restarting the shell...'
    } else { 'restart the shell to see everything (Settings > reload, or Caelestia.exe --restart)' }
}

function Get-Active { Read-JsonObject $ActiveFile }

function Start-Try([string]$file, [bool]$keep) {
    $b = Open-Bundle $file
    try {
        $active = Get-Active
        New-Item -ItemType Directory -Force $Home2 | Out-Null
        if (-not $active) {
            Write-JsonFile (Join-Path $Home2 'last-shell.json') @{ shellConfig = (Read-Json (Join-Path $Cfg 'caelestia\windows.json')).shellConfig }
            $saved = Save-Current "before trying $($b.manifest.name)" $b.manifest
            "your config is saved: $saved"
        } else {
            $saved = $active.saved
            "already trying '$($active.name)': switching to '$($b.manifest.name)' (your own config stays saved)"
        }
        Install-Bundle $b
        if ($keep) {
            if (Test-Path $ActiveFile) { Remove-Item $ActiveFile -Force }
            "applied '$($b.manifest.name)'$(if ($b.manifest.author) { " by $($b.manifest.author)" }). Your old config: aether-config restore $(Split-Path $saved -Leaf)"
        } else {
            Write-JsonFile $ActiveFile ([ordered]@{ name = $b.manifest.name; author = $b.manifest.author; file = $b.file; saved = $saved; since = (Get-Date).ToString('s') })
            "trying '$($b.manifest.name)'$(if ($b.manifest.author) { " by $($b.manifest.author)" }).  aether-config revert = back to yours,  aether-config keep = keep it"
        }
    } finally { $b.zip.Dispose() }
    Invoke-Reload
}

# ------------------------------------------------------------------------------------------------ commands
switch ($Command.ToLowerInvariant()) {
    'export' { Export-Bundle $Target }
    'try' { Start-Try $Target $false }
    'apply' { Start-Try $Target $true }
    'revert' {
        $a = Get-Active
        if (-not $a) { 'not trying anything: your own config is on'; break }
        Restore-Saved $a.saved
        Remove-Item $ActiveFile -Force
        "back to your own config (from $($a.saved))"
        Invoke-Reload
    }
    'keep' {
        $a = Get-Active
        if (-not $a) { 'not trying anything'; break }
        Remove-Item $ActiveFile -Force
        "keeping '$($a.name)'. Your old config is still saved: aether-config restore $(Split-Path $a.saved -Leaf)"
    }
    'restore' {
        if (-not $Target) { throw 'which one? see aether-config saved' }
        $dir = Join-Path $SavedDir $Target
        if (-not (Test-Path (Join-Path $dir 'index.json'))) { throw "no saved config '$Target' (see aether-config saved)" }
        if (-not (Get-Active)) { $now = Save-Current "before restoring $Target"; "current config saved first: $now" }
        Restore-Saved $dir
        if (Test-Path $ActiveFile) { Remove-Item $ActiveFile -Force }
        "restored $Target"
        Invoke-Reload
    }
    'saved' {
        if (-not (Test-Path $SavedDir)) { 'nothing saved yet'; break }
        Get-ChildItem $SavedDir -Directory | Sort-Object Name -Descending | ForEach-Object {
            $i = Read-JsonObject (Join-Path $_.FullName 'index.json')
            '{0}   {1}' -f $_.Name, $i.why
        }
    }
    'status' {
        $a = Get-Active
        if ($a) { "trying '$($a.name)' since $($a.since)  (aether-config revert / keep)" } else { 'your own config is on' }
    }
    'info' {
        $b = Open-Bundle $Target
        try {
            $m = $b.manifest
            "$($m.name)$(if ($m.author) { "  by $($m.author)" })   made $($m.created)"
            if ($m.shell) { "shell: $($m.shell)" }
            foreach ($s in $m.slots) { '  {0,-18} {1} file(s)' -f $s.id, @($s.files).Count }
            foreach ($p in $m.media.PSObject.Properties) { '  {0,-18} {1}' -f $p.Name, $p.Value }
        } finally { $b.zip.Dispose() }
    }
    'register' {
        $self = $PSCommandPath
        $ps = (Get-Command pwsh -ErrorAction SilentlyContinue).Source
        if (-not $ps) { $ps = (Get-Command powershell).Source }
        $base = 'HKCU:\Software\Classes'
        New-Item "$base\.aether" -Force | Set-ItemProperty -Name '(default)' -Value 'Aether.Config'
        New-Item "$base\Aether.Config" -Force | Set-ItemProperty -Name '(default)' -Value 'Aether config'
        New-Item "$base\Aether.Config\shell\open\command" -Force |
            Set-ItemProperty -Name '(default)' -Value "`"$ps`" -NoProfile -ExecutionPolicy Bypass -NoExit -File `"$self`" try `"%1`""
        'double-clicking a .aether file now tries it'
    }
    default {
        (Get-Content $PSCommandPath | Select-Object -Skip 1 -First 12) -replace '^# ?', ''
    }
}
