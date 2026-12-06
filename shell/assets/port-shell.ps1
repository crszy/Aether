# Ports a Linux Quickshell shell to Windows as its own config: ~/.config/quickshell/<name>, run with
# Caelestia.exe --config <name> (Aether settings > Quickshell configs > Run), Super+Escape goes back to Aether.
# Used by Aether Settings > Quickshell configs > "Port a shell"; works by hand too:
#   port-shell.ps1 -Url <git repo | GitHub page | .zip link> [-Name <folder name>] [-Launcher <Caelestia.exe>]
#   port-shell.ps1 -Folder <a folder on this PC>              [-Name <folder name>] [-Launcher <Caelestia.exe>]
#   port-shell.ps1 -Name <an existing config>                 (fix + check again, e.g. after an update)
# Steps: get it (install-config.ps1: git clone / download, Windows-unsafe file names, symlinks, the per-shell fixes in
# shell-patches.json), apply the fixes every Linux shell needs (Port-Fixes below, safe to run again), turn its Hyprland
# keybinds into Windows hotkeys (port-keys.ps1, with a key back to Aether), then compile every QML file with qmlcheck.ps1
# and report what still fails.
# The config is marked ported (.aether\port.json), so Update runs the fixes again after pulling.
# Output: progress lines, "PORT FAIL <file> :: <error>" per file that still fails, "PORT CHECK <n> files, <m> failed",
# and last "OK <name>" or "ERROR <what went wrong>".
param([string]$Url = "", [string]$Folder = "", [string]$Name = "", [string]$Launcher = "", [switch]$NoCheck)
$ErrorActionPreference = 'Stop'
function Fail($m) { [Console]::Out.WriteLine("ERROR $m"); exit 1 }
$root = Join-Path $env:USERPROFILE '.config\quickshell'
New-Item -ItemType Directory -Force $root | Out-Null
. (Join-Path $PSScriptRoot 'port-fixes.ps1')   # Port-Fixes

# A file named like a singleton of a module it imports (ambxst's calendar/Calendar.qml vs QtQuick.Controls' Calendar)
# fails with "qmldir defines type as singleton, but no pragma Singleton found in type X", and its users with
# "Type X unavailable". Read off the check: X.qml -> LocalX.qml, and `X {` -> `LocalX {` on each line that failed.
# Returns $true when it changed something (check again).
function Fix-NameClashes([string]$dir, [string[]]$lines) {
    $changed = $false
    $renamed = @{}
    foreach ($l in $lines) {
        foreach ($m in [regex]::Matches($l, '(?<p>[\w./-]+/)?(?<x>\w+)\.qml: qmldir defines type as singleton, but no pragma Singleton found in type \k<x>\b')) {
            $rel = "$($m.Groups['p'].Value)$($m.Groups['x'].Value).qml"
            if ($renamed.ContainsKey($rel)) { continue }
            $x = $m.Groups['x'].Value
            $from = Join-Path $dir ($rel -replace '/', '\')
            $to = Join-Path (Split-Path $from) "Local$x.qml"
            if (-not (Test-Path -LiteralPath $from) -or (Test-Path -LiteralPath $to)) { continue }
            Move-Item -LiteralPath $from $to
            $renamed[$rel] = $x
            Write-Host "Windows fix: $rel -> Local$x.qml (its name clashes with Qt's own $x)"
            $changed = $true
        }
    }
    if (-not $renamed.Count) { return $changed }
    $names = @($renamed.Values | Sort-Object -Unique)
    foreach ($l in $lines) {
        foreach ($m in [regex]::Matches($l, '(?<f>[\w./-]+\.qml):(?<n>\d+):\d+: Type (?<x>\w+) unavailable')) {
            $x = $m.Groups['x'].Value
            if ($names -notcontains $x) { continue }
            $f = Join-Path $dir ($m.Groups['f'].Value -replace '/', '\')
            if (-not (Test-Path -LiteralPath $f)) { continue }
            $text = [IO.File]::ReadAllText($f)
            $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
            $rows = $text -split "`r?`n"
            $i = [int]$m.Groups['n'].Value - 1
            if ($i -ge $rows.Count) { continue }
            $new = [regex]::Replace($rows[$i], "\b$x(\s*\{)", "Local$x`$1")
            if ($new -eq $rows[$i]) { continue }
            $rows[$i] = $new
            [IO.File]::WriteAllText($f, ($rows -join $nl), (New-Object Text.UTF8Encoding $false))
        }
    }
    return $changed
}

try {
    if ($Url) {
        $last = ''
        # its own process: it writes its ERROR line straight to the console and exits
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'install-config.ps1'), '-Url', $Url)
        if ($Name) { $a += @('-Name', $Name) }
        if ($Launcher) { $a += @('-Launcher', $Launcher) }
        $ErrorActionPreference = 'Continue'
        & powershell.exe @a 2>&1 | ForEach-Object { $l = "$_"; if ($l.Trim()) { $last = $l }; if ($l.Trim() -and $l -notmatch '^(OK|ERROR) ') { Write-Output $l } }
        $ErrorActionPreference = 'Stop'
        if ($last -notmatch '^OK (.+)$') { Fail ($last -replace '^ERROR ', '') }
        $Name = $Matches[1]
    } elseif ($Folder) {
        $Folder = $Folder.Trim().Trim('"')
        if (-not (Test-Path -LiteralPath $Folder -PathType Container)) { Fail "No folder $Folder" }
        $shell = Get-ChildItem -LiteralPath $Folder -Recurse -Filter shell.qml -File -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '\\\.git\\' } | Sort-Object { $_.FullName.Split('\').Count } | Select-Object -First 1
        if (-not $shell) { Fail "No shell.qml in $Folder - that is not a Quickshell config" }
        if (-not $Name) { $Name = $shell.Directory.Name }
        $Name = ($Name -replace '[^\w.-]', '-').Trim('.-')
        $dest = Join-Path $root $Name
        if ((Resolve-Path -LiteralPath $shell.Directory.FullName).Path.TrimEnd('\') -ne $dest.TrimEnd('\')) {
            if (Test-Path $dest) { Fail "~/.config/quickshell/$Name already exists - pick another name or remove that folder" }
            Write-Output "Copying $($shell.Directory.FullName)"
            robocopy $shell.Directory.FullName $dest /E /XD .git node_modules /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { Fail "Copying it in failed (robocopy $LASTEXITCODE)" }
        }
    } elseif (-not $Name) {
        Fail "Give a link (-Url), a folder (-Folder) or an installed config (-Name)"
    }
    $dest = Join-Path $root $Name
    if (-not (Test-Path (Join-Path $dest 'shell.qml'))) { Fail "~/.config/quickshell/$Name has no shell.qml" }

    Write-Output "Applying Windows fixes"
    $n = Port-Fixes $dest
    Write-Output "Windows fixes: $n change(s)"
    $meta = Join-Path $dest '.aether'
    New-Item -ItemType Directory -Force $meta | Out-Null
    [IO.File]::WriteAllText((Join-Path $meta 'port.json'), (@{ ported = (Get-Date).ToString('s'); fixes = $n } | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))

    # its keys live in the repo's Hyprland config, which Windows doesn't read: turn the shell's binds into Windows
    # hotkeys (port-keys.ps1), plus a key back to Aether. The Hyprland folder: in the config, kept in .aether\hypr by
    # the install, next to it in the folder given, or (a config ported before that was kept) fetched again
    $hasHypr = { @(Get-ChildItem -LiteralPath $dest -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in ".conf", ".lua" -and $_.FullName.Substring($dest.Length) -match '\\hypr[^\\]*\\' -and $_.FullName -notmatch '\\(\.git|node_modules)\\' }).Count -gt 0 }
    if ($Folder -and -not (& $hasHypr)) {
        foreach ($d in @(Get-ChildItem -LiteralPath $Folder -Recurse -Directory -Filter 'hypr*' -ErrorAction SilentlyContinue |
                Where-Object { $_.FullName -notmatch '\\(\.git|node_modules)\\' -and $_.FullName -notlike "$dest*" } | Select-Object -First 4)) {
            robocopy $d.FullName (Join-Path $meta "hypr\$($d.Name)") *.conf *.lua /S /NFL /NDL /NJH /NJS /NP | Out-Null
        }
    }
    if (-not (& $hasHypr) -and (Test-Path (Join-Path $meta 'source.json'))) {
        Write-Output "Getting its Hyprland config (for its keys)"
        $ErrorActionPreference = 'Continue'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'install-config.ps1') -HyprOnly -Name $Name 2>&1 | Out-Null
        $ErrorActionPreference = 'Stop'
    }
    . (Join-Path $PSScriptRoot 'port-keys.ps1')
    [void](Port-Keybinds $dest $Launcher)

    if (-not $NoCheck) {
        Write-Output "Checking every QML file (this can take a minute)"
        $report = Join-Path $meta 'port-check.txt'
        $lines = @(& (Join-Path $PSScriptRoot 'qmlcheck.ps1') -Dir $dest -Name "port-$Name" 2>&1 | ForEach-Object { "$_" })
        if (Fix-NameClashes $dest $lines) {
            Write-Output "Checking again"
            $lines = @(& (Join-Path $PSScriptRoot 'qmlcheck.ps1') -Dir $dest -Name "port-$Name" 2>&1 | ForEach-Object { "$_" })
        }
        [IO.File]::WriteAllLines($report, [string[]]$lines, (New-Object Text.UTF8Encoding $false))
        foreach ($l in $lines) {
            if ($l -match '^QMLCHECK FAIL (.*)$') { Write-Output "PORT FAIL $($Matches[1])" }
            elseif ($l -match '^QMLCHECK DONE (\d+) files, (\d+) failed') { Write-Output "PORT CHECK $($Matches[1]) files, $($Matches[2]) failed" }
            elseif ($l -match '^QMLCHECK ABORTED: (.*)$') { Write-Output "PORT CHECK could not finish: $($Matches[1])" }
        }
    }
    Write-Output "OK $Name"
} catch {
    Fail $_.Exception.Message
}
