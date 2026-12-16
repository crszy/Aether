# Puts together what Aether's installer installs, in dist\stage\Aether, from the working install (dist\Aether,
# the one this PC runs; it is only read here) plus the extras. Then make-installer.ps1 packs it into AetherSetup.exe.
#   powershell -File stage-aether.ps1 [-NoPortable]
param([switch]$NoPortable)
$ErrorActionPreference = 'Stop'
$root  = 'C:\Users\Administrator\Desktop\CaelestiaWin'
$live  = "$root\dist\Aether"
$dist  = "$root\dist\stage\Aether"   # its own folder, never the one in use: this script empties it
$here  = $PSScriptRoot

# empty it rather than delete it (a shell or Explorer window sitting in the folder would block deleting it)
if (Test-Path $dist) { Get-ChildItem $dist -Force | Remove-Item -Recurse -Force }
New-Item -ItemType Directory -Force $dist | Out-Null

# 1. the program (no machine-specific Python venv, no logs, no stray folders)
robocopy $live $dist /E /NFL /NDL /NJH /NJS /NP /XD "$live\cli\venv" "$live\extras" "$live\source" "$live\setup-ui" "$live\config\build" "$live\config\Microsoft" /XF deploy.log *.pdb *.ilk *.before-* *.old-* *.running-* *.prev-spawn.exe *local-command-caveat* qs-hooktest.exe qs-jobtest.exe | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
# a folder left by a mistyped path once (it holds a copy of a Noctalia plugin list) - never shipped
Get-ChildItem -LiteralPath $dist -Directory | Where-Object { $_.Name -like 'C*Users*' } | Remove-Item -Recurse -Force
# the top folder ships only known files: anything else there (a saved chat export, old exe copies, logs) is the
# developer's own and stays out. Folders are kept; NOTICE.txt / source.zip / AetherUninstall.exe are added later.
$rootKeep = 'Aether.exe', 'Caelestia.exe', 'README.txt'   # Caelestia.exe = the launcher's old name: updaters up to 2.4.9 and old shortcuts look for it
Get-ChildItem -LiteralPath $dist -File -Force | Where-Object { $rootKeep -notcontains $_.Name } | ForEach-Object {
    "left out of the installer: $($_.Name)"
    Remove-Item -LiteralPath $_.FullName -Force
}
# PowerShell module caches that land in the config (Microsoft\Windows\PowerShell\ModuleAnalysisCache) are this PC's own
Get-ChildItem -LiteralPath "$dist\config" -Recurse -Directory -Filter Microsoft | Where-Object { Test-Path "$($_.FullName)\Windows\PowerShell" } | Remove-Item -Recurse -Force
# saved chat exports (date-stamped .txt) anywhere in the tree are the developer's own too
Get-ChildItem -LiteralPath $dist -Recurse -File -Filter '*.txt' | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}-\d{6}-' } | ForEach-Object {
    "left out of the installer: $($_.FullName.Substring($dist.Length + 1))"
    Remove-Item -LiteralPath $_.FullName -Force
}

# 2. the Visual C++ runtime next to qs.exe (friends' PCs may not have it; app-local copies are allowed)
$crt = Get-ChildItem 'C:\Program Files\Microsoft Visual Studio\2022\*\VC\Redist\MSVC\*\x64\Microsoft.VC14*.CRT' -Directory |
       Sort-Object FullName -Descending | Select-Object -First 1
if (-not $crt) { throw 'Visual C++ runtime folder not found' }
Copy-Item "$($crt.FullName)\*.dll" "$dist\qs\" -Force

# 3. the settings background video (the one behind Aether settings)
New-Item -ItemType Directory -Force "$dist\media" | Out-Null
$video = "$env:USERPROFILE\.config\caelestia\settings-background.mp4"
if (Test-Path $video) { Copy-Item $video "$dist\media\aether-background.mp4" }

# 4. AetherWM (grown from a komorebi fork, Komorebi License 2.0): source AND ready-built binaries - LGUG2Z gave
#    permission to ship the builds (PERMISSION.md), so nobody needs Rust. build-aether-tiling.ps1 copies them into
#    place after the user agrees to the license; -FromSource still builds from source.zip.
$tiling = "$dist\extras\aether-tiling"
robocopy "$root\aether-tiling" $tiling /E /NFL /NDL /NJH /NJS /NP /XD target* media .git "$root\aether-tiling\fork-patches\before-aetherwm" /XF demo.mp4 *.before-* AGENTS.md   # every Rust build folder (target, target-gnu2...) and the demo media stay out | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy (tiling) failed ($LASTEXITCODE)" }
Copy-Item "$here\build-aether-tiling.ps1" "$tiling\"
Copy-Item "$here\starter-hyprland.conf", "$here\starter-infinitedesk.conf" "$tiling\"
# GNU assembler (5 MB, GPL - source links in its README): lets the build run without Visual Studio
Copy-Item "$here\gnu-as" "$tiling\gnu-as" -Recurse -Force
# the ready-built binaries, from the GNU release build (target-gnu2); stale ones are refused
$wmBuild = "$root\aether-tiling\target-gnu2\release"
$newestSrc = Get-ChildItem "$root\aether-tiling" -Recurse -File -Include *.rs, Cargo.toml -Exclude *.before-* |
    Where-Object { $_.FullName -notmatch '\\target' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
foreach ($exe in 'aetherwm.exe', 'aetherwmc.exe') {
    $f = Get-Item "$wmBuild\$exe" -ErrorAction SilentlyContinue
    if (-not $f) { throw "$exe is not built - build aether-tiling (GNU, target-gnu2) first" }
    if ($f.LastWriteTime -lt $newestSrc.LastWriteTime) { throw "$exe is older than $($newestSrc.FullName) - rebuild aether-tiling first" }
}
New-Item -ItemType Directory -Force "$tiling\bin" | Out-Null
Copy-Item "$wmBuild\aetherwm.exe", "$wmBuild\aetherwmc.exe" "$tiling\bin\"

# 5. source of the compiled parts (the trees they are really built from) (GPL / LGPL: the QML is already source; these are the C++ pieces)
$srcOut = "$dist\source"
robocopy "$root\aether-repo\engine" "$srcOut\quickshell-windows" /E /NFL /NDL /NJH /NJS /NP /XD "$root\aether-repo\engine\build" .git /XF *.pdb *.obj *.before-* | Out-Null
robocopy "$root\dotfiles\caelestia-shell-win\plugin" "$srcOut\caelestia-plugin" /E /NFL /NDL /NJH /NJS /NP | Out-Null
robocopy "$root\aether-repo\launcher" "$srcOut\aether-launcher" *.cpp *.rc *.bat *.ico /NFL /NDL /NJH /NJS /NP | Out-Null
Copy-Item "$here\AetherSetup.cs" "$srcOut\" -ErrorAction SilentlyContinue

# 5b. both source trees ship as one zip each (thousands of small files make installing slow - Windows Defender
#     scans every file); build-aether-tiling.ps1 unzips its source when someone opts in
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Pack($dir, $zip) {
    if (Test-Path $zip) { Remove-Item $zip -Force }
    [System.IO.Compression.ZipFile]::CreateFromDirectory($dir, $zip, [System.IO.Compression.CompressionLevel]::Optimal, $false)
    Remove-Item $dir -Recurse -Force
}
$tilingSrc = "$dist\extras\aether-tiling-src"
Move-Item $tiling $tilingSrc
New-Item -ItemType Directory -Force $tiling | Out-Null
foreach ($f in 'bin', 'LICENSE.md', 'PERMISSION.md', 'README.md', 'build-aether-tiling.ps1', 'starter-hyprland.conf', 'starter-infinitedesk.conf', 'HYPRLAND-PLAN.md') { Move-Item "$tilingSrc\$f" "$tiling\" -ErrorAction SilentlyContinue }
Pack $tilingSrc "$tiling\source.zip"
Pack $srcOut "$dist\source.zip"

# 6. the setup (run by AetherSetup.exe from its temp copy): AetherSetup.qml goes into the config folder so it is
#    built from Caelestia's own parts; its media and finish script stay in setup-ui
New-Item -ItemType Directory -Force "$dist\setup-ui" | Out-Null
Copy-Item "$here\setup-ui\media" "$dist\setup-ui\media" -Recurse -Force
Copy-Item "$here\setup-ui\finish.ps1" "$dist\setup-ui\"
Copy-Item "$here\setup-ui\AetherSetup.qml" "$dist\config\AetherSetup.qml"

# 7. notice
Copy-Item "$here\NOTICE.txt" "$dist\NOTICE.txt"

$size = (Get-ChildItem $dist -Recurse -File | Measure-Object Length -Sum).Sum / 1MB
"staged $dist  ({0:N0} MB)" -f $size

if ($NoPortable) { return }

# 8. portable build: the same folder as a zip (unzip anywhere, run Aether.exe - no installer, no registry)
$portable = "$root\dist\Aether-portable.zip"
if (Test-Path $portable) { Remove-Item $portable -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory($dist, $portable, [System.IO.Compression.CompressionLevel]::Optimal, $true)
"portable $portable  ({0:N0} MB)" -f ((Get-Item $portable).Length / 1MB)
