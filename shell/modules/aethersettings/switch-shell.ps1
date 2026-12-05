# Switches the desktop to another Quickshell config (default: the lite shell). Caelestia.exe --config <name> stops
# the running shell and starts the named one; it is started through WMI so it survives this shell closing.
param([string]$To = 'lite')

$exe = 'C:\Users\Administrator\Desktop\CaelestiaWin\CaelestiaShell\Caelestia.exe'
$cmd = "`"$exe`" --config $To"
Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmd; CurrentDirectory = (Split-Path $exe) } | Out-Null
