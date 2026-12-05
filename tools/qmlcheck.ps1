# Compile-only check of a Quickshell config: copies its QML/JS to %TEMP%\aether-qmlcheck (so the live
# shell does not reload), compiles every .qml with the launcher's qs.exe and environment, and prints the
# failures. Clean = "QMLCHECK DONE n files, 0 failed".
#   tools\qmlcheck.ps1 -Name aether        (a folder under ~/.config/quickshell)
#   tools\qmlcheck.ps1 -Name ryoku -Extra "$env:USERPROFILE\Desktop\CaelestiaWin\CaelestiaShell\ryoku"
# AETHER_PKG overrides the CaelestiaShell package dir.
param([Parameter(Mandatory)][string]$Name, [string[]]$Extra = @())
$s = Join-Path $env:TEMP 'aether-qmlcheck'; New-Item -ItemType Directory -Force $s | Out-Null
$src = "$env:USERPROFILE\.config\quickshell\$Name"; $dst = "$s\$Name"
if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
robocopy $src $dst *.qml *.js *.mjs qmldir *.json /S /XD .git node_modules /NFL /NDL /NJH /NJS /NP | Out-Null
$dst = (Get-Item $dst).FullName
# A singleton compiled straight from its URL fails ("pragma Singleton used with a non composite singleton
# type") unless its folder's qmldir has been loaded first, which real code always does. So each singleton
# is checked through a probe file in its own folder that refers to it by name, the way the shell uses it.
$files = @(Get-ChildItem $dst -Recurse -Filter *.qml) | ForEach-Object {
  $rel = $_.FullName.Substring($dst.Length + 1).Replace('\', '/')
  if ([IO.File]::ReadAllText($_.FullName) -match '(?m)^pragma Singleton\s*$') {
    $probe = Join-Path $_.DirectoryName ("zz_probe_" + $_.BaseName + ".qml")
    "import QtQuick`nQtObject { readonly property var probe: $($_.BaseName) }" | Set-Content $probe -Encoding utf8
    $probe.Substring($dst.Length + 1).Replace('\', '/')   # probe first: it loads the folder's qmldir
  }
  $rel                                                    # then the file itself, which now reports real errors
}
$js = ($files | ForEach-Object { '"' + $_ + '"' }) -join ",`n"
@"
import Quickshell
import QtQuick
ShellRoot {
  Component.onCompleted: {
    const files = [
$js
    ];
    let bad = 0;
    for (const f of files) {
      const c = Qt.createComponent(Quickshell.shellPath(f), Component.PreferSynchronous);
      if (c.status === Component.Error) { bad++; console.warn("QMLCHECK FAIL " + f + " :: " + c.errorString().replace(/\n/g, " | ")); }
    }
    console.warn("QMLCHECK DONE " + files.length + " files, " + bad + " failed");
  }
}
"@ | Set-Content "$dst\zz_qmlcheck.qml" -Encoding utf8
$pkg = if ($env:AETHER_PKG) { $env:AETHER_PKG } else { "$env:USERPROFILE\Desktop\CaelestiaWin\CaelestiaShell" }; $q = "$pkg\qs"
$env:PATH = "$q;$pkg\caelestia\lib;$env:PATH"
$env:QML_IMPORT_PATH = (@($Extra) + @("$q\qml_modules", "$q\shims", "$pkg\caelestia\qml", "$q\qml")) -join ';'
$env:QT_PLUGIN_PATH = "$q\plugins"; $env:CAELESTIA_PACKAGE_DIR = $pkg
$log = "$s\$Name.log"
$p = Start-Process "$q\qs.exe" -ArgumentList @('-p', "`"$dst\zz_qmlcheck.qml`"") -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError "$log.err"
$t = 0; while (-not $p.HasExited -and $t -lt 240) { Start-Sleep 1; $t++; if ((Get-Content $log, "$log.err" -Raw -EA SilentlyContinue) -match 'QMLCHECK DONE') { break } }
if (-not $p.HasExited) { $p.Kill() }
Get-Content $log, "$log.err" -EA SilentlyContinue | Select-String 'QMLCHECK' | ForEach-Object {
  $l = $_.Line -replace 'file:///[^ ]*?aether-qmlcheck/[^/]+/', ''; $l.Substring(0, [Math]::Min(320, $l.Length)) }
