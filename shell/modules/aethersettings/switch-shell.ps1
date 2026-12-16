# Switches the desktop to another Quickshell config (default: the lite shell). Aether.exe --config <name> stops
# the running shell and starts the named one; it is started through WMI so it survives this shell closing.
param([string]$To = 'lite')

# the package this shell runs from (the launcher sets it); run by hand: the running shell's own folder
$pkg = $env:CAELESTIA_PACKAGE_DIR
if (-not $pkg) {
    $q = Get-Process qsw -ErrorAction SilentlyContinue | Where-Object Path | Select-Object -First 1
    if ($q) { $pkg = Split-Path (Split-Path $q.Path) }
}
if (-not $pkg) { throw 'Aether is not running from a package' }
$exe = Join-Path ($pkg -replace '/', '\') 'Aether.exe'
$cmd = "`"$exe`" --config $To"
Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmd; CurrentDirectory = (Split-Path $exe) } | Out-Null
