# Aether Settings > Rice > Saved rices: keep the whole look under a name, and put it back later.
#   saves.ps1 -Action list                          -> one JSON line: { ok, saves: [...], last }
#   saves.ps1 -Action save    -Label n:<uri-encoded name>
#   saves.ps1 -Action rename  -Id <id> -Label n:<uri-encoded name>
#   saves.ps1 -Action delete  -Id <id>
#   saves.ps1 -Action restore -Id <id> -Launcher <Aether.exe>   starts "apply" in a process of its own
#   saves.ps1 -Action apply   -Id <id> -Launcher <Aether.exe>   stops the shell, swaps the files, starts it again
# The shell keeps its settings in memory and writes whole files, so files are only swapped while it is stopped. It is
# also this script's parent, hence the second process (through WMI: it must outlive the shell).
# A save is a folder in ~/.config/aether-saves: index.json, files\<slot>\..., wallpaper.<ext>, settings-video.<ext> (the
# video behind Aether Settings) and windows-colours.json (Windows' light/dark mode and accent colour).
# Runs in Windows PowerShell 5.1 too. AETHER_SAVES_ROOT: a stand-in home, for tests.
param([string]$Action = 'list', [string]$Id = '', [string]$Label = '', [string]$Launcher = '')
$ErrorActionPreference = 'Stop'

$Root = $env:AETHER_SAVES_ROOT
$HomeDir = if ($Root) { $Root } else { $env:USERPROFILE }
$Local = if ($Root) { Join-Path $Root 'AppData\Local' } else { [Environment]::GetFolderPath('LocalApplicationData') }   # not the variable: a process started through WMI may lack it
$Roaming = if ($Root) { Join-Path $Root 'AppData\Roaming' } else { [Environment]::GetFolderPath('ApplicationData') }
$Cfg = Join-Path $HomeDir '.config'
$State = Join-Path $HomeDir '.local\state'
$Store = Join-Path $Cfg 'aether-saves'
$LastFile = Join-Path $Store 'last-restore.json'
$WinJson = Join-Path $Cfg 'caelestia\windows.json'
$WallTxt = Join-Path $State 'caelestia\wallpaper\path.txt'
$AetherPrefs = Join-Path $Cfg 'caelestia\aether-settings.json'
$NamesFile = Join-Path $State 'caelestia\rices.json'   # only the names, for ">rices" in the launchers (UserExt.qml, AetherUser.qml)
$Utf8 = New-Object Text.UTF8Encoding $false   # no BOM: Qt's JSON reader wants that

$KeepAuto = 10
$MaxFile = 8MB
$MaxWall = 80MB
$MaxVideo = 200MB
# backups, locks and leftovers are not part of a look
$Skip = '\.before-|\.bak$|\.backup|\.good|\.prev$|~$|\.log$|\.tmp$|\.lock$|\.aether-tmp$'
# windows.json keys that belong to this PC or to you, not to a look: a restore keeps today's value
$MachineKeys = @('komorebi', 'whkd', 'pinHash', 'pinSalt', 'displayName', 'weLastFile', 'weLastPickAt', 'setupPending',
    'configIntroShown', 'runAsAdmin', 'lockOnStart')

# id, folder, files: a regex on the path inside the folder. recurse: look in subfolders.
# exact: files the save does not have are taken away (they are settings: no file = the default).
# own: your own QML. Never taken away, only switched off with the "_" that UserExt.qml ignores.
$Slots = @(
    @{ id = 'caelestia'; path = "$Cfg\caelestia"; files = '^(?!paths\.json$).*\.json$|^rice\.conf$'; exact = $true }
    @{ id = 'user'; path = "$Cfg\caelestia\user"; files = '^(?!\.)'; recurse = $true; own = $true }
    @{ id = 'shelljson'; path = "$Local\caelestia"; files = '^(?!dms-wellbeing).*\.json$'; exact = $true }
    @{ id = 'monitors'; path = "$Local\caelestia\monitors"; files = '\.json$'; recurse = $true }
    @{ id = 'state'; path = "$State\caelestia"; files = '^scheme\.json$' }
    @{ id = 'wallpath'; path = "$State\caelestia\wallpaper"; files = '^path\.txt$' }
    @{ id = 'hypr'; path = "$Cfg\hypr"; files = '.'; recurse = $true }
    @{ id = 'aetherwm'; path = "$Cfg\aetherwm"; files = '.'; recurse = $true }
    @{ id = 'niri'; path = "$Cfg\niri"; files = '.'; recurse = $true }
    @{ id = 'alacritty'; path = "$Roaming\alacritty"; files = '.'; recurse = $true }
    @{ id = 'fastfetch'; path = "$Cfg\fastfetch"; files = '.'; recurse = $true }
    @{ id = 'cava'; path = "$Cfg\cava"; files = '.'; recurse = $true }
    @{ id = 'tacky-borders'; path = "$Cfg\tacky-borders"; files = '.'; recurse = $true }
    @{ id = 'starship'; path = $Cfg; files = '^starship\.toml$' }
    # the other shells' own settings
    @{ id = 'dss'; path = "$Cfg\rice"; files = '\.json$' }
    @{ id = 'ryoku'; path = "$Cfg\ryoku"; files = '\.(json|toml)$' }
    @{ id = 'ryoku-stage'; path = "$State\ryoku"; files = '^stage-walls\.json$' }
    @{ id = 'noctalia'; path = "$Cfg\noctalia"; files = '\.json$'; recurse = $true }
    @{ id = 'sekaipop'; path = "$Cfg\sekaipop"; files = '\.(json|toml|conf)$'; recurse = $true }
    @{ id = 'serpantinum'; path = "$Cfg\serpantinum"; files = '\.(json|toml|conf)$'; recurse = $true }
    @{ id = 'zenith'; path = "$State\zenith"; files = '^theme_config\.json$' }
    @{ id = 'dms'; path = "$Local\quickshell\dms"; files = '^settings\.json$' }
    @{ id = 'dms-session'; path = "$Local\State\dms"; files = '^session\.json$' }
    @{ id = 'end4'; path = "$Local\quickshell\illogical-impulse"; files = '^config\.json$' }
    @{ id = 'nucleus'; path = "$Local\quickshell\nucleus-shell\config"; files = '\.json$' }
)

# Windows' own colours. Only the values named here are ever saved or written.
$Reg = if ($Root) { 'HKCU:\Software\AetherSavesTest' } else { 'HKCU:\Software\Microsoft\Windows' }
$ColourKeys = [ordered]@{
    'CurrentVersion\Themes\Personalize' = @('AppsUseLightTheme', 'SystemUsesLightTheme', 'EnableTransparency', 'ColorPrevalence')
    'DWM' = @('AccentColor', 'ColorPrevalence', 'ColorizationColor', 'ColorizationAfterglow')
    'CurrentVersion\Explorer\Accent' = @('AccentPalette', 'StartColorMenu', 'AccentColorMenu')
}
$script:ColoursChanged = $false

function Write-Answer($o) {
    # plain ASCII: the console's code page must not touch names with accents or emoji
    $j = $o | ConvertTo-Json -Depth 8 -Compress
    [regex]::Replace($j, '[^\x20-\x7e]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
}
function Read-Json([string]$path) {
    $o = [IO.File]::ReadAllText($path, $Utf8) | ConvertFrom-Json
    if ($null -eq $o) { throw "$path is empty or not JSON" }
    $o
}
function Write-Json([string]$path, $o) {
    $tmp = "$path.aether-tmp"
    [IO.File]::WriteAllText($tmp, ($o | ConvertTo-Json -Depth 64), $Utf8)
    Move-Item -LiteralPath $tmp -Destination $path -Force
}
function Copy-To([string]$src, [string]$dst) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
    Copy-Item -LiteralPath $src -Destination $dst -Force
}
# pictures and videos are big and mostly the same in every save: one copy on the disk, linked from each save that has it.
# Files in a save are never changed, and deleting one save leaves the others' links alone.
function Copy-Big([string]$src, [string]$dst) {
    $f = Get-Item -LiteralPath $src -Force
    $twin = Get-ChildItem -LiteralPath $Store -Directory | Where-Object { $_.Name -match '^\d{8}-\d{6}(-\d+)?$' } |
        ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -File } |
        Where-Object { $_.Name -match '^(wallpaper|settings-video)\.' -and $_.Length -eq $f.Length -and $_.LastWriteTimeUtc -eq $f.LastWriteTimeUtc } |
        Select-Object -First 1
    if ($twin) {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
        try { $null = New-Item -ItemType HardLink -Path $dst -Value $twin.FullName; return } catch {}   # not on every drive
    }
    Copy-To $src $dst
}
function Test-SameFile([string]$a, [string]$b) {
    if (-not (Test-Path -LiteralPath $a -PathType Leaf) -or -not (Test-Path -LiteralPath $b -PathType Leaf)) { return $false }
    $x = Get-Item -LiteralPath $a -Force; $y = Get-Item -LiteralPath $b -Force
    $x.Length -eq $y.Length -and $x.LastWriteTimeUtc -eq $y.LastWriteTimeUtc
}
# the video behind Aether Settings: a path in its settings file
function Get-SettingsVideo {
    if (-not (Test-Path -LiteralPath $AetherPrefs)) { return '' }
    try { return [string](Read-Json $AetherPrefs).bgVideo } catch { return '' }
}
function Get-Colours {
    foreach ($k in $ColourKeys.Keys) {
        $key = Get-Item -LiteralPath "$Reg\$k" -ErrorAction SilentlyContinue
        if (-not $key) { continue }
        foreach ($n in $ColourKeys[$k]) {
            $v = $key.GetValue($n)
            if ($v -is [byte[]]) { [pscustomobject]@{ key = $k; name = $n; kind = 'Binary'; value = [Convert]::ToBase64String($v) } }
            elseif ($v -is [int]) { [pscustomobject]@{ key = $k; name = $n; kind = 'DWord'; value = $v } }
        }
    }
}
function Set-Colours([string]$file) {
    $now = @(Get-Colours)
    foreach ($c in @((Read-Json $file).values)) {
        if (@($ColourKeys.Keys) -notcontains $c.key -or $ColourKeys[[string]$c.key] -notcontains $c.name -or @('DWord', 'Binary') -notcontains $c.kind) { continue }
        $had = $now | Where-Object { $_.key -eq $c.key -and $_.name -eq $c.name }
        if ($had -and $had.kind -eq $c.kind -and [string]$had.value -ceq [string]$c.value) { continue }
        $path = "$Reg\$($c.key)"
        if (-not (Test-Path -LiteralPath $path)) { $null = New-Item -Path $path -Force }   # only when missing: -Force empties a key that is there
        $v = if ($c.kind -eq 'Binary') { , [Convert]::FromBase64String([string]$c.value) } else { [int]$c.value }
        $null = New-ItemProperty -LiteralPath $path -Name $c.name -PropertyType $c.kind -Value $v -Force
        $script:ColoursChanged = $true
    }
}
# open windows read the colours again
function Send-ColourChange {
    Add-Type -Namespace AetherSaves -Name Native -MemberDefinition '[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, string l, uint flags, uint ms, out IntPtr r);'
    $r = [IntPtr]::Zero
    $null = [AetherSaves.Native]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [IntPtr]::Zero, 'ImmersiveColorSet', 2, 2000, [ref]$r)
}
# written in place, and only when something changed: the shells watch this file
function Write-Names($saves) {
    try {
        $j = [ordered]@{ saves = @($saves | ForEach-Object { [ordered]@{ id = $_.id; name = $_.name; auto = $_.auto } }) } | ConvertTo-Json -Depth 4
        if ((Test-Path -LiteralPath $NamesFile) -and [IO.File]::ReadAllText($NamesFile, $Utf8) -eq $j) { return }
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($NamesFile))
        [IO.File]::WriteAllText($NamesFile, $j, $Utf8)
    } catch {}
}
function Get-SlotFiles($slot, [string]$dir) {
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return }
    $base = (Get-Item -LiteralPath $dir -Force).FullName.TrimEnd('\') + '\'
    Get-ChildItem -LiteralPath $dir -File -Recurse:([bool]$slot.recurse) |
        Where-Object { $_.Length -le $MaxFile -and $_.Name -notmatch $Skip } |
        ForEach-Object { $_.FullName.Substring($base.Length) } |
        Where-Object { $_ -match $slot.files }
}
function Get-SaveDir([string]$id) {
    if ($id -notmatch '^\d{8}-\d{6}(-\d+)?$') { throw 'That is not a saved rice' }
    $d = Join-Path $Store $id
    if (-not (Test-Path -LiteralPath (Join-Path $d 'index.json'))) { throw 'That saved rice is gone' }
    $d
}
function Get-Label {
    $n = if ($Label.StartsWith('n:')) { [Uri]::UnescapeDataString($Label.Substring(2)) } else { $Label }
    $n = ($n -replace '[\x00-\x1f]', ' ').Trim()
    if (-not $n) { throw 'Give it a name first' }
    if ($n.Length -gt 60) { $n = $n.Substring(0, 60) }
    $n
}

function Save-Rice([string]$name, [bool]$auto) {
    [void][IO.Directory]::CreateDirectory($Store)
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $id = $stamp; $n = 1
    while (Test-Path -LiteralPath (Join-Path $Store $id)) { $n++; $id = "$stamp-$n" }
    # under a working name until it is whole: a save that was cut short never shows in the list
    $work = Join-Path $Store "$id.part"
    try {
        $have = @()
        foreach ($s in $Slots) {
            foreach ($rel in @(Get-SlotFiles $s $s.path)) {
                Copy-To (Join-Path $s.path $rel) (Join-Path $work "files\$($s.id)\$rel")
            }
            $have += $s.id
        }
        $wall = ''; $copy = ''; $shell = 'aether'
        if (Test-Path -LiteralPath $WallTxt) { $wall = [IO.File]::ReadAllText($WallTxt, $Utf8).Trim() }
        if ($wall -and (Test-Path -LiteralPath $wall -PathType Leaf) -and (Get-Item -LiteralPath $wall).Length -le $MaxWall) {
            $copy = 'wallpaper' + [IO.Path]::GetExtension($wall)
            Copy-Big $wall (Join-Path $work $copy)
        }
        $video = Get-SettingsVideo; $clip = ''
        if ($video -and (Test-Path -LiteralPath $video -PathType Leaf) -and (Get-Item -LiteralPath $video).Length -le $MaxVideo) {
            $clip = 'settings-video' + [IO.Path]::GetExtension($video)
            Copy-Big $video (Join-Path $work $clip)
        }
        if (Test-Path -LiteralPath $WinJson) { $w = (Read-Json $WinJson).shellConfig; if ($w) { $shell = [string]$w } }
        [void][IO.Directory]::CreateDirectory($work)
        Write-Json (Join-Path $work 'windows-colours.json') @{ values = @(Get-Colours) }
        # slots: what this version of the script looked at, so a later one knows a missing file from an unknown one
        Write-Json (Join-Path $work 'index.json') ([ordered]@{ format = 1; name = $name; auto = $auto
                created = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss'); shell = $shell; wallpaper = $copy
                video = $clip; slots = $have })
        Move-Item -LiteralPath $work -Destination (Join-Path $Store $id)
    } catch {
        if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
        throw
    }
    $id
}

# your own QML that the save does not know: off ("_" in front), never deleted
function Disable-Own([string]$dir, [string]$rel, $saved) {
    $leaf = Split-Path $rel -Leaf; $parent = Split-Path $rel
    if (-not $parent -or $leaf -notmatch '\.qml$') { return }
    $full = Join-Path $dir $rel
    $twin = if ($leaf.StartsWith('_')) { $leaf.Substring(1) } else { "_$leaf" }
    if ($saved -contains (Join-Path $parent $twin)) { Remove-Item -LiteralPath $full -Force; return }   # the same piece, switched the other way
    if ($leaf.StartsWith('_')) { return }
    $to = "_$leaf"; $n = 1
    while (Test-Path -LiteralPath (Join-Path (Split-Path $full) $to)) { $n++; $to = '_' + [IO.Path]::GetFileNameWithoutExtension($leaf) + "-$n.qml" }
    Rename-Item -LiteralPath $full -NewName $to
}

function Install-Rice([string]$dir) {
    $index = Read-Json (Join-Path $dir 'index.json')
    $mine = if (Test-Path -LiteralPath $WinJson) { Read-Json $WinJson }
    foreach ($s in $Slots) {
        if (@($index.slots) -notcontains $s.id) { continue }
        $from = Join-Path $dir "files\$($s.id)"
        $saved = @(Get-SlotFiles $s $from)
        foreach ($rel in @(Get-SlotFiles $s $s.path)) {
            if ($saved -contains $rel) { continue }
            if ($s.own) { Disable-Own $s.path $rel $saved }
            elseif ($s.exact -and $rel -ne 'windows.json') { Remove-Item -LiteralPath (Join-Path $s.path $rel) -Force }
        }
        foreach ($rel in $saved) {
            if ($s.id -eq 'caelestia' -and $rel -eq 'windows.json') { continue }   # merged below
            Copy-To (Join-Path $from $rel) (Join-Path $s.path $rel)
        }
    }
    $savedWin = Join-Path $dir 'files\caelestia\windows.json'
    if (Test-Path -LiteralPath $savedWin) {
        $look = [ordered]@{}
        foreach ($p in (Read-Json $savedWin).PSObject.Properties) { if ($MachineKeys -notcontains $p.Name) { $look[$p.Name] = $p.Value } }
        if ($mine) {
            foreach ($k in $MachineKeys) { $p = $mine.PSObject.Properties[$k]; if ($p) { $look[$k] = $p.Value } }
            # that Quickshell config may have been removed since
            $want = [string]$look['shellConfig']
            if ($want -and $want -ne 'aether' -and -not (Test-Path -LiteralPath "$Cfg\quickshell\$want\shell.qml")) { $look['shellConfig'] = $mine.shellConfig }
        }
        Write-Json $WinJson $look
    }
    # the picture itself, when it was moved or deleted since
    if ($index.wallpaper -and (Test-Path -LiteralPath $WallTxt)) {
        $wall = [IO.File]::ReadAllText($WallTxt, $Utf8).Trim()
        if ($wall -and -not (Test-Path -LiteralPath $wall)) {
            $to = Join-Path $Store ('pictures\' + (Split-Path $dir -Leaf) + [IO.Path]::GetExtension($index.wallpaper))
            Copy-To (Join-Path $dir $index.wallpaper) $to
            [IO.File]::WriteAllText($WallTxt, $to, $Utf8)
        }
    }
    # the same for the video behind Aether Settings. Yours is never written over: if another one has its name now, the
    # saved copy gets a place of its own
    if ($index.video) {
        $clip = Join-Path $dir $index.video
        $video = Get-SettingsVideo
        if ($video -and (Test-Path -LiteralPath $clip) -and -not (Test-SameFile $video $clip)) {
            $to = Join-Path $Store ('pictures\' + (Split-Path $dir -Leaf) + '-settings' + [IO.Path]::GetExtension($index.video))
            if (-not (Test-SameFile $to $clip)) { Copy-To $clip $to }
            $p = Read-Json $AetherPrefs; $p.bgVideo = $to.Replace('\', '/'); Write-Json $AetherPrefs $p
        }
    }
    # last, so a file that could not be copied leaves Windows alone. A save from before this existed has no such file.
    $colours = Join-Path $dir 'windows-colours.json'
    if (Test-Path -LiteralPath $colours) { Set-Colours $colours }
}

function Invoke-Apply {
    $result = [ordered]@{ ok = $true; error = ''; name = ''; undo = ''; at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss') }
    try {
        $dir = Get-SaveDir $Id
        $result.name = [string](Read-Json (Join-Path $dir 'index.json')).name
        if ($Launcher) { Start-Process -FilePath $Launcher -ArgumentList '--stop' -Wait -WindowStyle Hidden }
        $undo = Save-Rice ("Before " + ($result.name -replace '^(Before )+', '')) $true   # now, not earlier: the shell has written everything it had in memory
        $result.undo = $undo
        try { Install-Rice $dir } catch {
            $why = $_.Exception.Message
            try { Install-Rice (Join-Path $Store $undo) } catch { $why += " (and going back failed too: $($_.Exception.Message))" }
            throw $why
        }
        # only the automatic ones are ever thrown away by themselves
        @(Get-Saves | Where-Object { $_.auto -and $_.id -ne $Id } | Select-Object -Skip $KeepAuto) |
            ForEach-Object { Remove-Item -LiteralPath (Join-Path $Store $_.id) -Recurse -Force }
        Write-Names @(Get-Saves)
    } catch {
        $result.ok = $false; $result.error = $_.Exception.Message
    } finally {
        try { Write-Json $LastFile $result } catch {}
        if ($Launcher) {
            Start-Process -FilePath $Launcher -ArgumentList '--restart' -WindowStyle Hidden
            $ctl = Join-Path (Split-Path $Launcher) 'qs\hyprctl.exe'
            if (Test-Path -LiteralPath $ctl) { try { & $ctl reload 2>&1 | Out-Null } catch {} }   # the WM reads hyprland.conf again
        }
        # after the start, not before: a hung window must not keep the desktop away
        if ($script:ColoursChanged -and -not $Root) { try { Send-ColourChange } catch {} }
    }
    $result
}

function Get-Saves {
    if (-not (Test-Path -LiteralPath $Store)) { return }
    Get-ChildItem -LiteralPath $Store -Directory | Where-Object { $_.Name -match '^\d{8}-\d{6}(-\d+)?$' } | Sort-Object Name -Descending | ForEach-Object {
        try { $i = Read-Json (Join-Path $_.FullName 'index.json') } catch { return }
        $made = $i.created; if ($made -is [datetime]) { $made = $made.ToString('yyyy-MM-ddTHH:mm:ss') }   # pwsh 7 turns it into a date
        [pscustomobject]@{ id = $_.Name; name = [string]$i.name; auto = [bool]$i.auto; created = $made; shell = [string]$i.shell
            wallpaper = $(if ($i.wallpaper) { (Join-Path $_.FullName $i.wallpaper).Replace('\', '/') } else { '' }) }
    }
}
function Get-List {
    $last = $null
    if (Test-Path -LiteralPath $LastFile) {
        try { $l = Read-Json $LastFile; $last = @{ ok = [bool]$l.ok; error = [string]$l.error; name = [string]$l.name } } catch {}
    }
    $all = @(Get-Saves)
    Write-Names $all
    @{ ok = $true; saves = $all; last = $last }
}

try {
    switch ($Action) {
        'list' { $out = Get-List }
        'save' { $new = Save-Rice (Get-Label) $false; $out = Get-List; $out.saved = $new }
        'rename' {
            $f = Join-Path (Get-SaveDir $Id) 'index.json'
            $i = Read-Json $f; $i.name = Get-Label; $i.auto = $false   # a name of your own: yours to keep
            if ($i.created -is [datetime]) { $i.created = $i.created.ToString('yyyy-MM-ddTHH:mm:ss') }
            Write-Json $f $i; $out = Get-List
        }
        'delete' { Remove-Item -LiteralPath (Get-SaveDir $Id) -Recurse -Force; $out = Get-List }
        'restore' {
            $null = Read-Json (Join-Path (Get-SaveDir $Id) 'index.json')
            if (-not $Launcher -or -not (Test-Path -LiteralPath $Launcher)) { throw 'Start Aether with Aether.exe to use this' }
            $exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            $line = "`"$exe`" -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Action apply -Id $Id -Launcher `"$Launcher`""
            $si = New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{ ShowWindow = [uint16]0 }
            $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $line; ProcessStartupInformation = $si }
            if ($r.ReturnValue -ne 0) { throw "Windows did not start the helper (code $($r.ReturnValue))" }
            $out = @{ ok = $true; restarting = $true }
        }
        'apply' { $out = Invoke-Apply }
        default { throw "unknown action '$Action'" }
    }
} catch { $out = @{ ok = $false; error = $_.Exception.Message } }
Write-Answer $out
