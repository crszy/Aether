# Switches the desktop to another Quickshell config (default: the lite shell). Started through WMI so it is not a
# child of the shell that is about to be closed by Caelestia.exe --config <name>.
param([string]$To = 'lite')
$exe = 'C:\Users\Administrator\Desktop\CaelestiaWin\CaelestiaShell\Caelestia.exe'
Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
    CommandLine = "`"$exe`" --config $To"
    CurrentDirectory = (Split-Path $exe)
} | Out-Null
