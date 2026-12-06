# aether in PowerShell (loaded from the profile; see install-path.ps1). hyprctl, hyprlua, qs / quickshell and aether
# are on PATH already; this adds what the Linux terminal does after a copy: a Quickshell shell that git clone, cp /
# Copy-Item, mv / Move-Item or robocopy puts into ~/.config/quickshell/<name> is ported for Windows right after, so
# `qs -c <name>` runs it.
$global:AetherBin = $PSScriptRoot
$global:AetherQsRoot = Join-Path $env:USERPROFILE '.config\quickshell'

function global:Get-AetherConfigs {
    if (Test-Path $global:AetherQsRoot) { @(Get-ChildItem $global:AetherQsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object Name) } else { @() }
}

# ports the configs that $Before did not have (and that were never ported)
function global:Invoke-AetherAutoport([string[]]$Before) {
    foreach ($name in (Get-AetherConfigs)) {
        if ($name -eq 'aether' -or $Before -contains $name) { continue }
        $full = Join-Path $global:AetherQsRoot $name
        if (Test-Path (Join-Path $full '.aether\port.json')) { continue }
        # the bash side decides: a config with shell.qml is ported, a repo with its shell further down gets a hint
        & (Join-Path $global:AetherBin 'aether.cmd') __autoport ($full -replace '\\', '/')
    }
}

function global:git {
    $before = Get-AetherConfigs
    $gitExe = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $gitExe) { Write-Error 'git is not installed'; return }
    & $gitExe.Source @args
    $rc = $LASTEXITCODE
    if ($rc -eq 0 -and $args.Count -gt 0 -and $args[0] -eq 'clone') { Invoke-AetherAutoport $before }
    $global:LASTEXITCODE = $rc
}

function global:Copy-AetherItem {
    $before = Get-AetherConfigs
    Microsoft.PowerShell.Management\Copy-Item @args
    if ($?) { Invoke-AetherAutoport $before }
}
function global:Move-AetherItem {
    $before = Get-AetherConfigs
    Microsoft.PowerShell.Management\Move-Item @args
    if ($?) { Invoke-AetherAutoport $before }
}
foreach ($name in 'cp', 'copy', 'mv', 'move') { Remove-Item "Alias:$name" -Force -ErrorAction SilentlyContinue }
Set-Alias -Scope Global -Option AllScope cp Copy-AetherItem
Set-Alias -Scope Global -Option AllScope copy Copy-AetherItem
Set-Alias -Scope Global -Option AllScope mv Move-AetherItem
Set-Alias -Scope Global -Option AllScope move Move-AetherItem

function global:robocopy {
    $before = Get-AetherConfigs
    & "$env:SystemRoot\System32\robocopy.exe" @args
    $rc = $LASTEXITCODE
    if ($rc -lt 8) { Invoke-AetherAutoport $before }
    $global:LASTEXITCODE = $rc
}
