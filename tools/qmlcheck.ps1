# The checker ships with the shell (Aether settings > Quickshell configs uses it after a port): shell/assets/qmlcheck.ps1
#   tools\qmlcheck.ps1 -Name aether        tools\qmlcheck.ps1 -Dir C:\some\config
& (Join-Path $PSScriptRoot '..\shell\assets\qmlcheck.ps1') @args
exit $LASTEXITCODE
