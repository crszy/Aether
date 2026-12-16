# Builds dist\AetherSetup.exe: stages the files (stage-aether.ps1), builds the uninstaller into them, zips them
# and builds the installer with the zip inside. Uses only what ships with Windows (.NET Framework csc.exe).
#   powershell -File make-installer.ps1 [-NoStage] [-NoPortable] [-OutName name.exe]
param([switch]$NoStage, [switch]$NoPortable, [string]$OutName = "AetherSetup.exe")
$ErrorActionPreference = 'Stop'
$root = 'C:\Users\Administrator\Desktop\CaelestiaWin'
$here = $PSScriptRoot
$dist = "$root\dist"
$stage = "$dist\stage\Aether"   # what gets packed (stage-aether.ps1 makes it); dist\Aether is the install in use
$csc  = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$ico  = "$root\dotfiles\caelestia-launcher\out\caelestia.ico"
$refs = '/r:System.Windows.Forms.dll', '/r:System.Drawing.dll', '/r:System.IO.Compression.dll', '/r:System.IO.Compression.FileSystem.dll', '/r:System.Web.Extensions.dll'
$mark = "/resource:$root\aether-repo\shell\assets\aether-mark.png,aether-mark.png"   # the Atlas card's mark

if (-not $NoStage) { & "$here\stage-aether.ps1" -NoPortable:$NoPortable }

# uninstaller (no payload) goes into the staged files
& $csc /nologo /target:winexe /optimize+ /define:UNINSTALL "/win32icon:$ico" @refs "/out:$stage\AetherUninstall.exe" "$here\AetherSetup.cs"
if ($LASTEXITCODE) { throw 'uninstaller build failed' }

# updater (no payload): checks GitHub for a newer release and runs its AetherSetup.exe --update <install folder>
& $csc /nologo /target:winexe /optimize+ /define:UPDATER "/win32icon:$ico" @refs $mark "/out:$stage\AetherUpdate.exe" "$here\AetherSetup.cs"
if ($LASTEXITCODE) { throw 'updater build failed' }

# sign-in helper (no payload): Aether signs you in by itself and locks at sign-in; runs elevated, keeps the password
# as Windows' own LSA secret (never in a file or the registry in plain text)
& $csc /nologo /target:winexe /optimize+ /define:SIGNIN "/win32icon:$ico" @refs $mark "/out:$stage\AetherSignIn.exe" "$here\AetherSetup.cs"
if ($LASTEXITCODE) { throw 'sign-in helper build failed' }

# payload
$zip = "$dist\payload.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip, [System.IO.Compression.CompressionLevel]::Optimal, $false)

# installer
& $csc /nologo /target:winexe /optimize+ "/win32icon:$ico" @refs $mark "/resource:$zip,payload.zip" "/out:$dist\$OutName" "$here\AetherSetup.cs"
if ($LASTEXITCODE) { throw 'installer build failed' }
Remove-Item $zip -Force
"built $dist\$OutName  ({0:N0} MB)" -f ((Get-Item "$dist\$OutName").Length / 1MB)
