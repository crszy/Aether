# Aether's Alt+Tab for a Quickshell shell that has none: AetherTaskView.qml next to its shell.qml, AetherTaskView {}
# in shell.qml, and Alt+Tab / Alt+Shift+Tab (Super+Tab too when the shell has nothing on it) in its Windows keybinds.
# A shell that already binds Alt+Tab is left alone. Safe to run again.
function Add-AetherTabs([string]$dir) {
    $shell = Join-Path $dir 'shell.qml'
    if (-not (Test-Path -LiteralPath $shell)) { return $false }
    $kb = Join-Path $dir 'defaults\windows\keybinds.json'
    $kbText = if (Test-Path -LiteralPath $kb) { [IO.File]::ReadAllText($kb) } else { '' }
    $qml = [IO.File]::ReadAllText($shell)
    if ($kbText -match '"Alt\+Tab"' -and $qml -notmatch 'AetherTaskView') { return $false } # its own Alt+Tab

    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'AetherTaskView.qml') (Join-Path $dir 'AetherTaskView.qml') -Force
    if ($qml -notmatch 'AetherTaskView \{\}') {
        $m = [regex]::Match($qml, '(?m)^(ShellRoot|Scope)\s*\{[^\r\n]*\r?\n')
        if (-not $m.Success) { return $false }
        $nl = if ($qml.Contains("`r`n")) { "`r`n" } else { "`n" }
        $qml = $qml.Insert($m.Index + $m.Length, "    AetherTaskView {} // Aether (Windows): Alt+Tab window switcher$nl")
        [IO.File]::WriteAllText($shell, $qml)
    }

    if ($kbText -notmatch '"Alt\+Tab"') {
        $new = @(
            '{ "keys": "Alt+Tab", "action": "global", "name": "caelestia:switcher", "description": "Switch windows" }',
            '{ "keys": "Alt+Shift+Tab", "action": "global", "name": "caelestia:switcherBack", "description": "Switch windows (back)" }'
        )
        if ($kbText -notmatch '"Super\+Tab"') { $new += '{ "keys": "Super+Tab", "action": "global", "name": "caelestia:taskview", "description": "Task view" }' }
        if ($kbText -match '"binds"\s*:\s*\[') {
            $m = [regex]::Match($kbText, '"binds"\s*:\s*\[')
            $empty = $kbText.Substring($m.Index + $m.Length) -match '^\s*\]'
            $kbText = $kbText.Insert($m.Index + $m.Length, "`n    " + ($new -join ",`n    ") + $(if ($empty) { "`n  " } else { ',' }))
        } else {
            New-Item -ItemType Directory -Force (Split-Path $kb) | Out-Null
            $kbText = "{`n  `"binds`": [`n    " + ($new -join ",`n    ") + "`n  ]`n}`n"
        }
        [IO.File]::WriteAllText($kb, $kbText)
    }
    return $true
}
