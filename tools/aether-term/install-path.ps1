# Makes aether's Linux tools work from any terminal without typing aether first (current user only, no administrator):
#   - <package>\bin on the user PATH: aether, hyprctl, hyprlua, qs / quickshell, hyprevents
#   - Hyprland's environment for the user: HYPRLAND_INSTANCE_SIGNATURE and XDG_RUNTIME_DIR, so hyprctl and Hyprland
#     scripts find the window manager's sockets (named pipes) from any shell
#   - a marked block in the PowerShell profiles that loads aether-profile.ps1 (git clone / cp of a Quickshell shell
#     into ~/.config/quickshell ports it, as in aether's terminal)
# Run by setup (finish.ps1) with -Dir <install folder>; -Remove undoes all of it (uninstall).
param([string]$Dir = (Split-Path $PSScriptRoot), [switch]$Remove)
$ErrorActionPreference = 'Stop'
$bin = Join-Path $Dir 'bin'

function Set-UserVar($name, $value) { [Environment]::SetEnvironmentVariable($name, $value, 'User') }  # broadcasts WM_SETTINGCHANGE
function Get-UserVar($name) { [Environment]::GetEnvironmentVariable($name, 'User') }

# ---- PATH: ours once, and no other Aether install's bin (a moved or older install) ----------------------------------
$parts = @((Get-UserVar 'Path') -split ';' | Where-Object { $_ -ne '' })
$keep = @($parts | Where-Object {
    $p = $_.TrimEnd('\')
    -not ($p -ieq $bin.TrimEnd('\')) -and -not (Test-Path (Join-Path $p 'aether-bashrc'))
})
if (-not $Remove) { $keep += $bin }
if (($keep -join ';') -ne ($parts -join ';')) { Set-UserVar 'Path' ($keep -join ';') }

# ---- Hyprland's environment ------------------------------------------------------------------------------------------
# the window manager names its pipes after %TEMP% exactly as processes see it (often the short C:\Users\ABCDEF~1 form)
$runtime = $(if ($env:TEMP) { $env:TEMP } else { [IO.Path]::GetTempPath() }).TrimEnd('\') -replace '\\', '/'
$ours = @{ HYPRLAND_INSTANCE_SIGNATURE = 'aether'; XDG_RUNTIME_DIR = $runtime }
foreach ($k in $ours.Keys) {
    $now = Get-UserVar $k
    $mark = Get-UserVar "AETHER_SET_$k"   # set only what we set before: never take over a value the user chose
    if ($Remove) {
        if ($mark -and $now -eq $mark) { Set-UserVar $k $null }
        if ($mark) { Set-UserVar "AETHER_SET_$k" $null }
    } elseif (-not $now -or ($mark -and $now -eq $mark)) {
        if ($now -ne $ours[$k]) { Set-UserVar $k $ours[$k] }
        if ($mark -ne $ours[$k]) { Set-UserVar "AETHER_SET_$k" $ours[$k] }
    }
}

# ---- PowerShell profiles ---------------------------------------------------------------------------------------------
$begin = '# >>> aether >>>'; $end = '# <<< aether <<<'
$block = @"
$begin
# aether's Linux tools in PowerShell (added by Aether's setup, removed by its uninstall)
if (Test-Path '$bin\aether-profile.ps1') { . '$bin\aether-profile.ps1' }
$end
"@
$docs = [Environment]::GetFolderPath('MyDocuments')
foreach ($profilePath in @((Join-Path $docs 'PowerShell\Microsoft.PowerShell_profile.ps1'), (Join-Path $docs 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'))) {
    $exists = Test-Path $profilePath
    if (-not $exists -and ($Remove -or -not (Test-Path (Split-Path $profilePath)))) { continue }
    $text = if ($exists) { [IO.File]::ReadAllText($profilePath) } else { '' }
    # the block is appended as "<newline><block><newline>" and cut back out exactly, so the rest of the file is
    # never touched (its own line ends, final newline or not, stay byte for byte)
    $clean = [regex]::Replace($text, '(?s)(?:\r?\n)?' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end) + '\r?\n?', '')
    $nl = if ($clean.Contains("`r`n")) { "`r`n" } elseif ($clean.Contains("`n")) { "`n" } else { "`r`n" }
    $new = if ($Remove) { $clean } elseif ($clean) { $clean + $nl + ($block -replace "`r?`n", $nl) + $nl } else { ($block -replace "`r?`n", $nl) + $nl }
    if ($new -cne $text) {
        if ($exists -and -not (Test-Path "$profilePath.before-aether")) { Copy-Item $profilePath "$profilePath.before-aether" }
        $bom = $false
        if ($exists) { $head = [IO.File]::ReadAllBytes($profilePath); $bom = $head.Length -ge 3 -and $head[0] -eq 0xEF -and $head[1] -eq 0xBB -and $head[2] -eq 0xBF }
        [IO.File]::WriteAllText($profilePath, $new, (New-Object Text.UTF8Encoding $bom))
    }
}
exit 0
