# Aether helper: the file side of the Helper page (modules/aethersettings/HelperPage.qml).
#   export                    -> a small .zip that shows an AI (or a person) your whole build: build.md, your settings
#                                (secrets removed), the shell files you changed, and SKILL.md that explains how to help
#   inspect -Pack <zip|dir>   -> what an Aether pack would change (its aether-pack.json + the files it brings), no changes
#   apply   -Pack <dir> [-Old <json>] -> copy the pack's files over your shell (a backup of each one first)
#   undo                      -> put back what the last apply changed
#   share -Kind <k> -Name <N> [-Cmds <json>] -> a small pack of ONE of your parts (user/<k>/<N>.qml) and the
#                                launcher commands that open it, for someone else to import
# A pack's files/ go to ~/.config/quickshell/aether, its user/ to ~/.config/caelestia/user (your own parts);
# "commands" in aether-pack.json are added to your launcher commands by the Helper page (and undo takes them out).
# Always prints one JSON line last: {"ok":true,...} or {"ok":false,"error":"..."}.
param(
    [string]$Action = 'export',
    [string]$Pack = '',
    [string]$Old = '',
    [string]$Out = '',
    [string]$Pkg = '',
    [string]$Kind = '',
    [string]$Name = '',
    [string]$Cmds = ''
)
$ErrorActionPreference = 'Stop'
$home2 = $env:USERPROFILE
$cfgHome = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $home2 '.config' }
$qsDir = Join-Path $cfgHome 'quickshell'
$aeDir = Join-Path $qsDir 'aether'
$meta = Join-Path $aeDir '.aether'
$caeDir = Join-Path $cfgHome 'caelestia'
$userDir = Join-Path $caeDir 'user'
# where a pack entry goes: "@user\..." = your own parts, everything else = the Aether shell
# .NET, not Get-FileHash: that one is missing when PSModulePath comes from a PowerShell 7 session
function Get-Sha([string]$p) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $f = [IO.File]::OpenRead($p)
    try { return [BitConverter]::ToString($sha.ComputeHash($f)) } finally { $f.Dispose(); $sha.Dispose() }
}
function Target([string]$rel) {
    if ($rel -like '@user\*') { return Join-Path $userDir $rel.Substring(6) }
    return Join-Path $aeDir $rel
}

function Say($o) { $o | ConvertTo-Json -Compress -Depth 8 }

# FNV-1a 64, the same hash Caelestia.exe writes into .aether/base.tsv (C# here: a PowerShell byte loop is too slow)
if (-not ('AeHash' -as [type])) {
    Add-Type -TypeDefinition @'
using System.IO;
public static class AeHash {
    public static string Fnv(string path) {
        ulong h = 1469598103934665603UL;
        byte[] buf = new byte[65536];
        using (FileStream f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
            int got;
            while ((got = f.Read(buf, 0, buf.Length)) > 0)
                for (int i = 0; i < got; i++) { h ^= buf[i]; h *= 1099511628211UL; }
        }
        return h.ToString("x16");
    }
}
'@
}

# files you changed or added in ~/.config/quickshell/<name>, compared with what Aether delivered (base.tsv)
function Get-Edits([string]$name) {
    $dir = Join-Path $qsDir $name
    $tsv = Join-Path $dir '.aether\base.tsv'
    $res = @{ edited = @(); added = @(); conflicts = @() }
    if (-not (Test-Path $tsv)) { return $res }
    $base = @{}
    foreach ($line in [IO.File]::ReadAllLines($tsv)) {
        $p = $line.Split("`t")
        if ($p.Count -ge 3) { $base[$p[2]] = @($p[0], [int64]$p[1]) }
    }
    foreach ($rel in $base.Keys) {
        $f = Join-Path $dir $rel
        if (-not (Test-Path -LiteralPath $f)) { continue }
        $len = (Get-Item -LiteralPath $f).Length
        if ($len -ne $base[$rel][1] -or [AeHash]::Fnv($f) -ne $base[$rel][0]) { $res.edited += $rel }
    }
    $skip = '(^|\\)(\.aether|\.git|\.qmlls|__pycache__)(\\|$)|\.before-|\.aether-new$|\.qmlc$|\.jsc$|\.bak$|\.good$'
    $root = [IO.Path]::GetFullPath($dir).TrimEnd('\') + '\'
    Get-ChildItem -LiteralPath $dir -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object {
        $rel = [IO.Path]::GetFullPath($_.FullName).Substring($root.Length)
        if ($rel -match '\.aether-new$') { $res.conflicts += $rel.Substring(0, $rel.Length - 11); return }
        if ($rel -match $skip) { return }
        if (-not $base.ContainsKey($rel)) { $res.added += $rel }
    }
    return $res
}

# settings with anything secret-looking taken out (PIN hash, tokens, passwords, API keys)
function Clean($v) {
    if ($v -is [System.Management.Automation.PSCustomObject]) {
        foreach ($p in @($v.PSObject.Properties)) {
            if ($p.Name -match '(?i)pin(hash|salt)?$|password|passwd|secret|token|api.?key|cookie|auth|credential') { $v.PSObject.Properties.Remove($p.Name); continue }
            $p.Value = Clean $p.Value
        }
    } elseif ($v -is [array]) {
        $a = New-Object System.Collections.ArrayList
        foreach ($x in $v) { [void]$a.Add((Clean $x)) }
        return ,($a.ToArray())   # the comma keeps an empty list a list (else PowerShell hands back null)
    }
    return $v
}
function Copy-Clean([string]$from, [string]$to) {
    try {
        $j = Get-Content -LiteralPath $from -Raw -Encoding UTF8 | ConvertFrom-Json
        $j = Clean $j
        New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null
        [IO.File]::WriteAllText($to, ($j | ConvertTo-Json -Depth 30), (New-Object Text.UTF8Encoding $false))
    } catch { }   # not JSON (or unreadable): left out rather than copied raw
}

function Export-Build {
    $stamp = Get-Date -Format 'yyyy-MM-dd-HHmm'
    $outDir = if ($Out) { $Out } else { Join-Path $home2 'Documents\Aether' }
    $work = Join-Path $env:TEMP "aether-build-$stamp"
    if (Test-Path $work) { Remove-Item $work -Recurse -Force }
    New-Item -ItemType Directory -Force $work, $outDir | Out-Null

    # settings
    Get-ChildItem -LiteralPath $caeDir -Filter *.json -File -ErrorAction SilentlyContinue | ForEach-Object {
        Copy-Clean $_.FullName (Join-Path $work "settings\caelestia\$($_.Name)")
    }
    foreach ($n in 'settings.json', 'colors.json', 'plugins.json') {
        $f = Join-Path $cfgHome "noctalia\$n"
        if (Test-Path $f) { Copy-Clean $f (Join-Path $work "settings\noctalia\$n") }
    }
    $win = $null
    try { $win = Get-Content (Join-Path $caeDir 'windows.json') -Raw | ConvertFrom-Json } catch { }
    $paths = $null
    try { $paths = Get-Content (Join-Path $caeDir 'paths.json') -Raw | ConvertFrom-Json } catch { }

    # your shell edits: your copy and the one Aether shipped, side by side
    $pkg = if ($Pkg) { $Pkg } elseif ($env:CAELESTIA_PACKAGE_DIR) { $env:CAELESTIA_PACKAGE_DIR } else { Split-Path (Split-Path $PSScriptRoot) }
    $shipped = @{ aether = (Join-Path $pkg 'config'); ryoku = (Join-Path $pkg 'ryoku\shell') }
    $edits = @{}
    foreach ($name in 'aether', 'ryoku') {
        $e = Get-Edits $name
        $edits[$name] = $e
        foreach ($rel in @($e.edited) + @($e.added)) {
            $src = Join-Path (Join-Path $qsDir $name) $rel
            if ((Get-Item -LiteralPath $src).Length -gt 2MB) { continue }   # big media: listed, not copied
            $dst = Join-Path $work "patches\$name\yours\$rel"
            New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
            Copy-Item -LiteralPath $src $dst
            $orig = Join-Path $shipped[$name] $rel
            if (Test-Path -LiteralPath $orig) {
                $d2 = Join-Path $work "patches\$name\shipped\$rel"
                New-Item -ItemType Directory -Force (Split-Path $d2) | Out-Null
                Copy-Item -LiteralPath $orig $d2
            }
        }
    }

    # your own parts (~/.config/caelestia/user): widgets, panels, lock, osd, skins, commands.json - the QML an AI
    # needs to see to help. Text files only (no media), JSON cleaned like the settings. .aether\ is Aether's own copy.
    $parts = @()
    if (Test-Path -LiteralPath $userDir) {
        $uRoot = [IO.Path]::GetFullPath($userDir).TrimEnd('\') + '\'
        $exDir = Join-Path $userDir '.aether\examples'
        Get-ChildItem -LiteralPath $userDir -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
            $rel = [IO.Path]::GetFullPath($_.FullName).Substring($uRoot.Length)
            if ($rel -like '.aether\*' -or $_.Length -gt 512KB -or $_.Extension -notmatch '^\.(qml|js|json|txt|md)$') { return }
            $dst = Join-Path $work "user\$rel"
            if ($_.Extension -eq '.json') { Copy-Clean $_.FullName $dst }
            else { New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null; Copy-Item -LiteralPath $_.FullName $dst }
            $ex = Join-Path $exDir $rel
            $same = (Test-Path -LiteralPath $ex) -and ((Get-Sha $ex) -eq (Get-Sha $_.FullName))
            $parts += @{ rel = $rel; same = $same }
        }
    }

    # build.md: everything about this build in one page
    $md = New-Object Text.StringBuilder
    [void]$md.AppendLine("# My Aether build ($stamp)")
    [void]$md.AppendLine('')
    [void]$md.AppendLine('Made by the Aether helper (`>aether export`). Read SKILL.md first: it says how this build is laid out and how to change it.')
    [void]$md.AppendLine('')
    [void]$md.AppendLine('## Which shell draws each part')
    if ($win) {
        foreach ($k in 'mixBar', 'mixLauncher', 'mixNotifs', 'mixOsd', 'mixLock', 'mixWallpaper', 'mixDock', 'mixDesktopWidgets', 'titleBars', 'settingsStyle') {
            if ($null -ne $win.$k) { [void]$md.AppendLine("- $k = ``$($win.$k)``") }
        }
        if ($win.distro) { [void]$md.AppendLine("- distro look = ``$($win.distro)``") }
        if ($null -ne $win.komorebi) { [void]$md.AppendLine("- window manager folder = ``$($win.komorebi)``") }
    }
    [void]$md.AppendLine('')
    [void]$md.AppendLine('## Game mode')
    if ($win) {
        [void]$md.AppendLine("- turns on by itself: ``$($win.autoGameMode)``; shell while playing: ``$($win.gmShell)``")
        [void]$md.AppendLine("- games: ``$($win.gmGames)``")
    }
    [void]$md.AppendLine('')
    [void]$md.AppendLine('## Wallpaper')
    if ($paths) { [void]$md.AppendLine("- one folder for every shell: ``$($paths.wallpaperDir)``") }
    [void]$md.AppendLine('')
    foreach ($name in 'aether', 'ryoku') {
        $e = $edits[$name]
        [void]$md.AppendLine("## Shell files you changed (~/.config/quickshell/$name)")
        if (-not ($e.edited.Count + $e.added.Count + $e.conflicts.Count)) { [void]$md.AppendLine('- none: this is the shell as Aether ships it'); [void]$md.AppendLine(''); continue }
        foreach ($r in ($e.edited | Sort-Object)) { [void]$md.AppendLine("- changed: ``$r``") }
        foreach ($r in ($e.added | Sort-Object)) { [void]$md.AppendLine("- added: ``$r``") }
        foreach ($r in ($e.conflicts | Sort-Object)) { [void]$md.AppendLine("- update waiting (both changed, the new one is ``$r.aether-new``): ``$r``") }
        [void]$md.AppendLine("Copies are in patches/$name/yours, with Aether's own version in patches/$name/shipped.")
        [void]$md.AppendLine('')
    }
    [void]$md.AppendLine('## Your own parts (~/.config/caelestia/user, copies in user/)')
    if (-not $parts.Count) { [void]$md.AppendLine('- none') }
    foreach ($p in ($parts | Sort-Object { $_.rel })) {
        $tag = if ($p.same) { ' (the example Aether ships, unchanged)' } else { '' }
        [void]$md.AppendLine("- ``$($p.rel)``$tag")
    }
    [void]$md.AppendLine('')
    $lu = Join-Path $meta 'last-update.txt'
    if (Test-Path $lu) {
        [void]$md.AppendLine('## Last Aether update')
        [void]$md.AppendLine('```')
        [void]$md.AppendLine((Get-Content $lu -Raw).Trim())
        [void]$md.AppendLine('```')
    }
    [IO.File]::WriteAllText((Join-Path $work 'build.md'), $md.ToString(), (New-Object Text.UTF8Encoding $false))
    Copy-Item (Join-Path $PSScriptRoot 'helper-SKILL.md') (Join-Path $work 'SKILL.md')

    $zip = Join-Path $outDir "aether-build-$stamp.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory($work, $zip)
    Remove-Item $work -Recurse -Force
    $n = 0; foreach ($e in $edits.Values) { $n += $e.edited.Count + $e.added.Count }
    Say @{ ok = $true; zip = $zip; folder = $outDir; edits = $n; size = (Get-Item $zip).Length }
}

# a pack: a folder or .zip with aether-pack.json and (optional) files/ laid out like ~/.config/quickshell/aether
function Open-Pack([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { throw "no pack at $p" }
    if ((Get-Item -LiteralPath $p).PSIsContainer) { $dir = $p }
    else {
        $dir = Join-Path $meta ("packs\" + [IO.Path]::GetFileNameWithoutExtension($p) + '-' + (Get-Date -Format 'yyyyMMddHHmmss'))
        New-Item -ItemType Directory -Force $dir | Out-Null
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $z = [IO.Compression.ZipFile]::OpenRead($p)
        try {
            $rootFull = [IO.Path]::GetFullPath($dir).TrimEnd('\') + '\'   # same form as $t below (8.3 names expanded)
            foreach ($en in $z.Entries) {
                if (-not $en.Name) { continue }
                $t = [IO.Path]::GetFullPath((Join-Path $dir $en.FullName))
                if (-not $t.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) { throw "unsafe path in pack: $($en.FullName)" }
                New-Item -ItemType Directory -Force (Split-Path $t) | Out-Null
                [IO.Compression.ZipFileExtensions]::ExtractToFile($en, $t, $true)
            }
        } finally { $z.Dispose() }
    }
    # a zip made by hand often has one folder around everything
    if (-not (Test-Path (Join-Path $dir 'aether-pack.json'))) {
        $one = @(Get-ChildItem -LiteralPath $dir -Directory)
        if ($one.Count -eq 1 -and (Test-Path (Join-Path $one[0].FullName 'aether-pack.json'))) { $dir = $one[0].FullName }
    }
    $mf = Join-Path $dir 'aether-pack.json'
    if (-not (Test-Path $mf)) { throw 'this is not an Aether pack (no aether-pack.json inside)' }
    return @{ dir = $dir; manifest = (Get-Content $mf -Raw -Encoding UTF8 | ConvertFrom-Json) }
}
function Pack-Files([string]$dir) {
    $fd = Join-Path $dir 'files'
    $list = @()
    if (-not (Test-Path $fd)) { return $list }
    $root = [IO.Path]::GetFullPath($fd).TrimEnd('\') + '\'
    $aeFull = [IO.Path]::GetFullPath($aeDir).TrimEnd('\') + '\'
    Get-ChildItem -LiteralPath $fd -Recurse -File | ForEach-Object {
        $rel = [IO.Path]::GetFullPath($_.FullName).Substring($root.Length)
        $t = [IO.Path]::GetFullPath((Join-Path $aeDir $rel))
        if (-not $t.StartsWith($aeFull, [StringComparison]::OrdinalIgnoreCase) -or $rel -match '^\.aether(\\|$)') { throw "unsafe path in pack: $rel" }
        $txt = ''
        if ($_.Length -lt 1MB) { $txt = [IO.File]::ReadAllText($_.FullName) }
        $list += @{ rel = $rel; src = $_.FullName; replaces = (Test-Path -LiteralPath $t); runs = [bool]($txt -match 'Process\s*\{|execDetached|startDetached|powershell|cmd\.exe|\.ps1|\.bat|\.exe') }
    }
    return $list
}
# user/ in a pack: your own parts (widgets, panels, lock, osd, dashboard, desktop, mods, skins)
function Pack-UserFiles([string]$dir) {
    $ud = Join-Path $dir 'user'
    $list = @()
    if (-not (Test-Path $ud)) { return $list }
    $root = [IO.Path]::GetFullPath($ud).TrimEnd('\') + '\'
    $uFull = [IO.Path]::GetFullPath($userDir).TrimEnd('\') + '\'
    Get-ChildItem -LiteralPath $ud -Recurse -File | ForEach-Object {
        $rel = [IO.Path]::GetFullPath($_.FullName).Substring($root.Length)
        $t = [IO.Path]::GetFullPath((Join-Path $userDir $rel))
        if (-not $t.StartsWith($uFull, [StringComparison]::OrdinalIgnoreCase)) { throw "unsafe path in pack: user\$rel" }
        if ($rel -ieq 'commands.json') { throw 'a pack adds launcher commands with "commands" in aether-pack.json, not by replacing commands.json' }
        $txt = ''
        if ($_.Length -lt 1MB) { $txt = [IO.File]::ReadAllText($_.FullName) }
        $list += @{ rel = "@user\$rel"; src = $_.FullName; replaces = (Test-Path -LiteralPath $t); runs = [bool]($txt -match 'Process\s*\{|execDetached|startDetached|powershell|cmd\.exe|\.ps1|\.bat|\.exe|Console\s*\{') }
    }
    return $list
}

function Inspect-Pack {
    $p = Open-Pack $Pack
    Say @{ ok = $true; dir = $p.dir; manifest = $p.manifest; files = @(Pack-Files $p.dir) + @(Pack-UserFiles $p.dir) }
}

function Apply-Pack {
    $p = Open-Pack $Pack
    $files = @(Pack-Files $p.dir) + @(Pack-UserFiles $p.dir)
    $u = Join-Path $meta ('undo\' + (Get-Date -Format 'yyyyMMddHHmmss'))
    New-Item -ItemType Directory -Force (Join-Path $u 'backup') | Out-Null
    $added = @()
    foreach ($f in $files) {
        $t = Target $f.rel
        if (Test-Path -LiteralPath $t) {
            $b = Join-Path $u "backup\$($f.rel)"
            New-Item -ItemType Directory -Force (Split-Path $b) | Out-Null
            Copy-Item -LiteralPath $t $b -Force
        } else { $added += $f.rel }
        New-Item -ItemType Directory -Force (Split-Path $t) | Out-Null
        Copy-Item -LiteralPath $f.src $t -Force
    }
    [IO.File]::WriteAllLines((Join-Path $u 'added.txt'), [string[]]$added)
    $name = if ($p.manifest.name) { [string]$p.manifest.name } else { Split-Path $p.dir -Leaf }
    [IO.File]::WriteAllText((Join-Path $u 'pack.txt'), $name)
    if ($Old -like 'uri:*') { $Old = [Uri]::UnescapeDataString($Old.Substring(4)) }  # sent URI-encoded: no quotes to mangle
    if ($Old) { [IO.File]::WriteAllText((Join-Path $u 'settings-before.json'), $Old, (New-Object Text.UTF8Encoding $false)) }
    Say @{ ok = $true; undo = $u; files = $files.Count; name = $name }
}

function Undo-Last {
    $ud = Join-Path $meta 'undo'
    $last = Get-ChildItem -LiteralPath $ud -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^\d{14}$' } | Sort-Object Name | Select-Object -Last 1
    if (-not $last) { throw 'nothing to undo' }
    $bk = Join-Path $last.FullName 'backup'
    $n = 0
    if (Test-Path $bk) {
        $root = [IO.Path]::GetFullPath($bk).TrimEnd('\') + '\'
        Get-ChildItem -LiteralPath $bk -Recurse -File | ForEach-Object {
            $rel = [IO.Path]::GetFullPath($_.FullName).Substring($root.Length)
            $t = Target $rel
            New-Item -ItemType Directory -Force (Split-Path $t) | Out-Null
            Copy-Item -LiteralPath $_.FullName $t -Force; $n++
        }
    }
    $af = Join-Path $last.FullName 'added.txt'
    if (Test-Path $af) { foreach ($rel in [IO.File]::ReadAllLines($af)) { if ($rel) { $t = Target $rel; if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Force; $n++ } } } }
    $old = ''
    $sf = Join-Path $last.FullName 'settings-before.json'
    if (Test-Path $sf) { $old = [IO.File]::ReadAllText($sf) }
    $name = ''
    $pf = Join-Path $last.FullName 'pack.txt'
    if (Test-Path $pf) { $name = [IO.File]::ReadAllText($pf) }
    Rename-Item -LiteralPath $last.FullName ('undone-' + $last.Name)
    Say @{ ok = $true; files = $n; settings = $old; name = $name }
}

function Share-Part {
    if ($Name -notmatch '^[A-Za-z0-9][\w-]*$') { throw "pick a simple name (letters, numbers, - and _): $Name" }
    if ($Kind -notmatch '^(widgets|panels|lock|osd|dashboard|desktop|mods)$') { throw "not a kind of part: $Kind" }
    $src = Join-Path $userDir "$Kind\$Name.qml"
    if (-not (Test-Path -LiteralPath $src)) { $src = Join-Path $userDir "$Kind\_$Name.qml" }
    if (-not (Test-Path -LiteralPath $src)) { throw "no $Kind/$Name.qml in $userDir" }
    $stamp = Get-Date -Format 'yyyy-MM-dd-HHmm'
    $outDir = if ($Out) { $Out } else { Join-Path $home2 'Documents\Aether' }
    $work = Join-Path $env:TEMP "aether-share-$Name-$stamp"
    if (Test-Path $work) { Remove-Item $work -Recurse -Force }
    New-Item -ItemType Directory -Force (Join-Path $work "user\$Kind"), $outDir | Out-Null
    Copy-Item -LiteralPath $src (Join-Path $work "user\$Kind\$Name.qml")
    if ($Cmds -like 'uri:*') { $Cmds = [Uri]::UnescapeDataString($Cmds.Substring(4)) }
    $cl = @()
    if ($Cmds) { $cl = [object[]]@(ConvertFrom-Json $Cmds | ForEach-Object { $_ }) }   # unrolled: PS 5 would nest the array
    $m = [ordered]@{ name = $Name; about = "$Kind/$Name.qml, shared from the Aether helper"; commands = $cl }
    [IO.File]::WriteAllText((Join-Path $work 'aether-pack.json'), ($m | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding $false))
    # files it points at on this PC (a video, a picture) don't travel with it: say which
    $txt = [IO.File]::ReadAllText($src)
    $local = @([regex]::Matches($txt, '"((?:file:/{2,3})?(?:[A-Za-z]:|~)[\\/][^"]+)"') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
    $zip = Join-Path $outDir "aether-$Name-$stamp.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory($work, $zip)
    Remove-Item $work -Recurse -Force
    Say @{ ok = $true; zip = $zip; folder = $outDir; size = (Get-Item $zip).Length; commands = $cl.Count; local = $local }
}

try {
    switch ($Action) {
        'export' { Export-Build }
        'inspect' { Inspect-Pack }
        'apply' { Apply-Pack }
        'undo' { Undo-Last }
        'share' { Share-Part }
        default { throw "unknown action $Action" }
    }
} catch {
    Say @{ ok = $false; error = $_.Exception.Message }
}
