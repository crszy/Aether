# Port-Keybinds <config dir> [<Caelestia.exe>]: a Linux shell's keys live in Hyprland's config (hyprland.conf, or the
# Lua config of Hyprland 0.5x), which nothing reads on Windows. So Super did nothing, and neither did the keys for the
# overview or the screenshot. Every bind there that talks to the shell becomes an Aether hotkey in
# <config>\defaults\windows\keybinds.json (the engine loads that file for each config):
#   exec, qs -c x ipc call <target> <function> [args]   -> {"action":"ipc", target, function, args}
#   global, quickshell:<name>                           -> {"action":"global", "name":"quickshell:<name>"}
#   a release bind of Super alone (SUPER + SUPER_L)     -> {"keys":"Super", "onRelease":true}  (tap Super)
# The Lua config is read with a small evaluator: string variables joined with .. (QS_IPC = QS .. " ipc call "), and
# helper functions that wrap hl.bind (local function shell(keys, call) hl.bind(keys, hl.dsp.exec_cmd(ipcCall .. call))).
# Window-manager binds (focus, workspaces, move) are left out: on Windows those belong to Aether's window manager.
# Hardware keys (XF86 volume and brightness) are left to Windows. Where to look: any *.conf / *.lua under a folder
# named hypr* in the config, and <config>\.aether\hypr (install-config.ps1 keeps the repo's hypr folder there).
# A keybinds.json someone edited by hand is left as it is (it has no "madeBy": "aether-port").
# Returns how many binds it wrote.

function Get-LuaArgs([string]$s, [int]$open) {
    # the text between the paren at $open and its partner, split on top-level commas; $null when unbalanced
    $depth = 0; $q = $null; $start = $open + 1; $parts = New-Object Collections.Generic.List[string]
    for ($i = $open; $i -lt $s.Length; $i++) {
        $c = $s[$i]
        if ($q) {
            if ($c -eq '\') { $i++; continue }
            if ($c -eq $q) { $q = $null }
            continue
        }
        if ($c -eq '"' -or $c -eq "'") { $q = $c; continue }
        if ($c -eq '-' -and $i + 1 -lt $s.Length -and $s[$i + 1] -eq '-') {   # a comment: to the end of the line
            $nl = $s.IndexOf("`n", $i); if ($nl -lt 0) { break }; $i = $nl; continue
        }
        if ('({['.Contains($c)) { $depth++; continue }
        if (')}]'.Contains($c)) {
            $depth--
            if ($depth -eq 0) { $parts.Add($s.Substring($start, $i - $start).Trim()); return @{ args = $parts; end = $i } }
            continue
        }
        if ($c -eq ',' -and $depth -eq 1) { $parts.Add($s.Substring($start, $i - $start).Trim()); $start = $i + 1 }
    }
    return $null
}

function Eval-Lua([string]$expr, [hashtable]$luaVars) {
    # "a" .. b .. 'c' with b a known string; $null when any part is not known
    $out = ''
    foreach ($t in [regex]::Matches($expr.Trim(), '"((?:\\.|[^"\\])*)"|''((?:\\.|[^''\\])*)''|([A-Za-z_][\w.]*)|(\.\.)|(\S)')) {
        if ($t.Groups[4].Success) { continue }
        if ($t.Groups[5].Success) { return $null }
        if ($t.Groups[3].Success) {
            $n = $t.Groups[3].Value
            if (-not $luaVars.ContainsKey($n)) { return $null }
            $out += $luaVars[$n]; continue
        }
        $v = if ($t.Groups[1].Success) { $t.Groups[1].Value } else { $t.Groups[2].Value }
        $out += [regex]::Replace($v, '\\(.)', { param($m) switch ($m.Groups[1].Value) { 'n' { "`n" } 't' { "`t" } default { $m.Groups[1].Value } } })
    }
    return $out
}

function Convert-HyprKeys([string[]]$mods, [string]$key) {
    # Hyprland's names -> the engine's "Super+Shift+S"; $null for a key Windows can't or shouldn't bind here
    $order = @('Ctrl', 'Super', 'Alt', 'Shift')
    $have = @{}
    foreach ($m in $mods) {
        $m = $m.Trim(); if (-not $m) { continue }
        $n = switch -regex ($m.ToUpper()) {
            '^(SUPER|WIN|MOD4|LOGO|META)$' { 'Super' } '^SHIFT$' { 'Shift' } '^(CTRL|CONTROL)$' { 'Ctrl' } '^(ALT|MOD1)$' { 'Alt' } default { $null }
        }
        if (-not $n) { return $null }
        $have[$n] = $true
    }
    $key = $key.Trim()
    if ($key -match '^(?i)(SUPER|ALT|CTRL|CONTROL|SHIFT)_[LR]$') {   # a modifier tapped alone
        $n = @{ SUPER = 'Super'; ALT = 'Alt'; CTRL = 'Ctrl'; CONTROL = 'Ctrl'; SHIFT = 'Shift' }[$Matches[1].ToUpper()]
        $have.Remove($n)
        if ($have.Count) { return $null }
        return $n
    }
    if (-not $key -or $key -match '^(?i)(XF86|mouse|code:|switch:)') { return $null }
    if ($key.Length -eq 1) { $key = $key.ToUpper() }
    return ((@($order | Where-Object { $have[$_] }) + $key) -join '+')
}

function Convert-HyprCommand([string]$cmd) {
    # "qs -c x ipc call region screenshot || grim ..." -> @{ target; function; args }, or $null when it is not the shell
    if ($cmd -notmatch '(?:^|[\s;&|(])(?:qs|quickshell|caelestia-shell)(?:\.exe)?\s[^|;&]*?\bipc\s+(?:-\S+\s+)*call\s+([^|;&]+)') { return $null }
    $words = @([regex]::Matches($Matches[1].Trim(), '"[^"]*"|''[^'']*''|\S+') | ForEach-Object { $_.Value.Trim('"', "'") })
    if ($words.Count -lt 2) { return $null }
    return @{ target = $words[0]; function = $words[1]; args = @($words | Select-Object -Skip 2) }
}

function Port-Keybinds([string]$dir, [string]$launcher = '') {
    $utf8 = New-Object Text.UTF8Encoding $false
    $kb = Join-Path $dir 'defaults\windows\keybinds.json'
    if (Test-Path -LiteralPath $kb) {
        $old = [IO.File]::ReadAllText($kb)
        if ($old -notmatch '"madeBy"\s*:\s*"aether-port"' -and $old -notmatch '"description"\s*:\s*"back to Aether"') {
            Write-Host "Keys: defaults\windows\keybinds.json was changed by hand - left as it is"
            return 0
        }
    }
    $files = @(Get-ChildItem -LiteralPath $dir -Recurse -File -Include *.conf, *.lua -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName.Substring($dir.Length) -match '\\(\.aether\\)?hypr[^\\]*\\' -and $_.FullName -notmatch '\\(\.git|node_modules)\\' })
    $found = New-Object Collections.Generic.List[object]
    $add = {
        param($keys, $b, $desc, $from)
        if (-not $keys -or -not $b) { return }
        $b.keys = $keys
        if ($desc) { $b.description = $desc }
        $found.Add([pscustomobject]$b)
    }

    # --- Lua: string variables first (every file: variables.lua defines what keybinds.lua uses), then binds
    $lua = @($files | Where-Object Extension -eq '.lua' | ForEach-Object { [IO.File]::ReadAllText($_.FullName) })
    $luaVars = @{}
    for ($pass = 0; $pass -lt 4; $pass++) {
        foreach ($t in $lua) {
            foreach ($m in [regex]::Matches($t, '(?m)^[ \t]*(?:local[ \t]+)?([A-Za-z_]\w*)[ \t]*=[ \t]*([^\r\n]+?)[ \t]*(?:--[^\r\n]*)?\r?$')) {
                $v = Eval-Lua $m.Groups[2].Value $luaVars
                if ($null -ne $v) { $luaVars[$m.Groups[1].Value] = $v }
            }
        }
    }
    $luaBind = {
        param([string]$text, [int]$at, [hashtable]$scope)
        $a = Get-LuaArgs $text $at
        if (-not $a -or $a.args.Count -lt 2) { return }
        $keysText = Eval-Lua $a.args[0] $scope
        if (-not $keysText) { return }
        $parts = @($keysText -split '\+' | ForEach-Object { $_.Trim() })
        $keys = Convert-HyprKeys ($parts | Select-Object -SkipLast 1) $parts[-1]
        $opts = if ($a.args.Count -ge 3) { $a.args[2] } else { '' }
        $release = $opts -match '\brelease\s*=\s*true'
        $desc = if ($opts -match 'description\s*=\s*"([^"]*)"') { $Matches[1] -replace '^[^:]{1,30}:\s*', '' } else { '' }
        $act = $a.args[1]
        $b = $null
        if ($act -match '^hl\.dsp\.global\s*\(') {
            $g = Get-LuaArgs $act $act.IndexOf('(')
            $name = if ($g) { Eval-Lua $g.args[0] $scope }
            if ($name) { $b = @{ action = 'global'; name = $name } }
        } elseif ($act -match '^hl\.dsp\.exec_cmd\s*\(') {
            $g = Get-LuaArgs $act $act.IndexOf('(')
            $cmd = if ($g) { Eval-Lua $g.args[0] $scope }
            $c = if ($cmd) { Convert-HyprCommand $cmd }
            if ($c) { $b = @{ action = 'ipc'; target = $c.target; function = $c.function; args = $c.args } }
        }
        if ($b -and ($release -or $keys -in 'Super', 'Alt', 'Ctrl', 'Shift')) { $b.onRelease = $true }
        & $add $keys $b $desc
    }
    foreach ($t in $lua) {
        # helper functions around hl.bind: remember their parameters and the hl.bind inside
        $helpers = @{}
        foreach ($m in [regex]::Matches($t, '(?m)^[ \t]*(?:local[ \t]+)?function[ \t]+([A-Za-z_]\w*)[ \t]*\(([^)]*)\)')) {
            $endM = [regex]::Match($t.Substring($m.Index), '(?m)^end\b')
            if (-not $endM.Success) { continue }
            $body = $t.Substring($m.Index + $m.Length, $endM.Index - $m.Length)
            $bi = $body.IndexOf('hl.bind(')
            if ($bi -lt 0) { continue }
            $helpers[$m.Groups[1].Value] = @{ params = @($m.Groups[2].Value -split ',' | ForEach-Object { $_.Trim() }); body = $body; at = $bi + 7; start = $m.Index; stop = $m.Index + $endM.Index }
        }
        foreach ($m in [regex]::Matches($t, 'hl\.bind\(')) {
            if (@($helpers.Values | Where-Object { $m.Index -gt $_.start -and $m.Index -lt $_.stop }).Count) { continue }
            & $luaBind $t ($m.Index + 7) $luaVars
        }
        foreach ($h in $helpers.Keys) {
            foreach ($m in [regex]::Matches($t, "(?<![\w.:])$h\s*\(")) {
                if (@($helpers.Values | Where-Object { $m.Index -ge $_.start -and $m.Index -lt $_.stop }).Count) { continue }
                $a = Get-LuaArgs $t ($m.Index + $m.Length - 1)
                if (-not $a) { continue }
                $scope = $luaVars.Clone()
                $p = $helpers[$h].params
                for ($i = 0; $i -lt $p.Count -and $i -lt $a.args.Count; $i++) {
                    $v = Eval-Lua $a.args[$i] $luaVars
                    if ($null -ne $v) { $scope[$p[$i]] = $v }
                }
                $before = $found.Count
                & $luaBind $helpers[$h].body $helpers[$h].at $scope
                # the helper's own description is built from a parameter: take the call's text
                if ($found.Count -gt $before -and -not $found[-1].PSObject.Properties['description']) {
                    $d = @($a.args | Select-Object -Skip 2 | ForEach-Object { Eval-Lua $_ $luaVars } | Where-Object { $_ -and $_ -match '\s' })
                    if ($d.Count) { $found[-1] | Add-Member description $d[0] }
                }
            }
        }
    }

    # --- hyprland.conf: $var = value, bind[flags] = MODS, key, dispatcher, params
    $vars = @{}
    foreach ($f in @($files | Where-Object Extension -eq '.conf')) {
        foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
            if ($line -match '^\s*\$(\w+)\s*=\s*(.*?)\s*$') { $vars[$Matches[1]] = $Matches[2]; continue }
            if ($line -notmatch '^\s*bind([a-z]*)\s*=\s*(.*)$') { continue }
            $flags = $Matches[1]; $rest = $Matches[2] -replace '\s+#\s.*$', ''
            foreach ($k in @($vars.Keys | Sort-Object Length -Descending)) { $rest = $rest.Replace('$' + $k, $vars[$k]) }
            $f4 = $rest -split ',', 4
            if ($f4.Count -lt 3) { continue }
            if ($flags -match 'd') {   # binddr: a description before the dispatcher
                $f5 = $rest -split ',', 5
                $desc = $f5[2].Trim(); $f4 = @($f5[0], $f5[1], $f5[3], $(if ($f5.Count -gt 4) { $f5[4] } else { '' }))
            } else { $desc = '' }
            $keys = Convert-HyprKeys ($f4[0] -split '[\s_]+') $f4[1]
            $disp = $f4[2].Trim().ToLower(); $arg = if ($f4.Count -gt 3) { $f4[3].Trim() } else { '' }
            $b = $null
            if ($disp -eq 'global' -and $arg) { $b = @{ action = 'global'; name = $arg } }
            elseif ($disp -eq 'exec') {
                $c = Convert-HyprCommand $arg
                if ($c) { $b = @{ action = 'ipc'; target = $c.target; function = $c.function; args = $c.args } }
            }
            if ($b -and ($flags -match 'r' -or $keys -in 'Super', 'Alt', 'Ctrl', 'Shift')) { $b.onRelease = $true }
            & $add $keys $b $desc
        }
    }

    # one bind per key combo (the first one wins, like Hyprland's own first match)
    $seen = @{}; $binds = New-Object Collections.Generic.List[object]
    foreach ($b in $found) {
        if ($seen.ContainsKey($b.keys.ToLower())) { continue }
        $seen[$b.keys.ToLower()] = $true
        $binds.Add($b)
    }
    # the person's own app keys (exec binds in %LOCALAPPDATA%\caelestia\keybinds.json, like Super+Shift+A ->
    # Alacritty) belong to them, not to a shell: they come along into every port and win over the shell's bind on
    # the same key. Only exec binds: a "global" there names one of Aether's own shortcuts, which a port doesn't have.
    $userKb = Join-Path $env:LOCALAPPDATA 'caelestia\keybinds.json'
    if (Test-Path -LiteralPath $userKb) {
        try { $mine = @((Get-Content -Raw -LiteralPath $userKb | ConvertFrom-Json).binds) } catch { $mine = @() }
        foreach ($u in $mine) {
            if (-not $u -or $u.action -ne 'exec' -or -not $u.keys -or -not $u.command -or $u.disabled) { continue }
            $k = $u.keys.ToLower()
            $taken = @($binds | Where-Object { $_.keys.ToLower() -eq $k })
            foreach ($t in $taken) { [void]$binds.Remove($t); Write-Host "Keys: $($u.keys) is yours (was the shell's '$($t.description)')" }
            $binds.Add([pscustomobject]@{ keys = $u.keys; action = 'exec'; command = $u.command; description = $(if ($u.description) { $u.description } else { 'yours: ' + [IO.Path]::GetFileNameWithoutExtension(($u.command -replace '^\s*"([^"]+)".*$', '$1' -replace '^\s*(\S+).*$', '$1')) }); from = 'user' })
            $seen[$k] = $true
        }
    }
    if ($launcher) {   # a way back to Aether, on a key the shell doesn't use
        $back = @('Super+Escape', 'Ctrl+Super+Escape', 'Ctrl+Alt+Super+Escape') | Where-Object { -not $seen.ContainsKey($_.ToLower()) } | Select-Object -First 1
        $binds.Add([pscustomobject]@{ keys = $back; action = 'exec'; command = "`"$($launcher -replace '\\', '/')`" --config aether"; description = 'back to Aether' })
        Write-Host "Keys: $back = back to Aether"
    }
    if (-not $binds.Count) { return 0 }
    New-Item -ItemType Directory -Force (Split-Path $kb) | Out-Null
    $json = [pscustomobject]@{ madeBy = 'aether-port'; binds = $binds.ToArray() } | ConvertTo-Json -Depth 6
    [IO.File]::WriteAllText($kb, $json, $utf8)
    $n = @($binds | Where-Object { $_.description -ne 'back to Aether' }).Count
    Write-Host "Keys: $n of the shell's Hyprland binds -> defaults\windows\keybinds.json$(if (-not $files.Count) { ' (no Hyprland config found)' })"
    return $n
}
