# Compile-only check of a Quickshell config: copies its QML/JS to %TEMP%\aether-qmlcheck (so the live
# shell does not reload), compiles every .qml with the launcher's qs.exe and environment, and prints the
# failures. Clean = "QMLCHECK DONE n files, 0 failed".
#   tools\qmlcheck.ps1 -Name aether        (a folder under ~/.config/quickshell)
#   tools\qmlcheck.ps1 -Name ryoku -Extra "$env:USERPROFILE\Desktop\CaelestiaWin\CaelestiaShell\ryoku"
# AETHER_PKG overrides the CaelestiaShell package dir.
#
# Singletons: real code never compiles a singleton from its URL; it reaches it by name through the
# folder's qmldir. The checker has to compile it from its URL, so (1) a probe file in the same folder that
# names it goes first and loads the qmldir, and (2) if the singleton still fails with "pragma Singleton used
# with a non composite singleton type" (an earlier file in the same engine already registered it as a plain
# type, e.g. AetherSettings pulls in M3 through its window), it is rechecked alone in a fresh qs process.
# A real error fails there too; the ordering artifact does not.
param([Parameter(Mandatory)][string]$Name, [string[]]$Extra = @())
$s = Join-Path $env:TEMP 'aether-qmlcheck'; New-Item -ItemType Directory -Force $s | Out-Null
$src = "$env:USERPROFILE\.config\quickshell\$Name"; $dst = "$s\$Name"
if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
robocopy $src $dst *.qml *.js *.mjs qmldir *.json /S /XD .git node_modules /NFL /NDL /NJH /NJS /NP | Out-Null
$dst = (Get-Item $dst).FullName

$pkg = if ($env:AETHER_PKG) { $env:AETHER_PKG } else { "$env:USERPROFILE\Desktop\CaelestiaWin\CaelestiaShell" }; $q = "$pkg\qs"
$env:PATH = "$q;$pkg\caelestia\lib;$env:PATH"
$env:QML_IMPORT_PATH = (@($Extra) + @("$q\qml_modules", "$q\shims", "$pkg\caelestia\qml", "$q\qml")) -join ';'
$env:QT_PLUGIN_PATH = "$q\plugins"; $env:CAELESTIA_PACKAGE_DIR = $pkg

# Compiles $list (paths relative to $dst) in one qs process; returns @{ Fail = @{path = message}; Done = bool }.
function Invoke-QmlCompile([string[]]$list, [string]$tag) {
  $js = ($list | ForEach-Object { '"' + $_ + '"' }) -join ",`n"
  @"
import Quickshell
import QtQuick
ShellRoot {
  Component.onCompleted: {
    const files = [
$js
    ];
    for (const f of files) {
      const c = Qt.createComponent(Quickshell.shellPath(f), Component.PreferSynchronous);
      if (c.status === Component.Error) console.warn("QMLCHECK FAIL " + f + " :: " + c.errorString().replace(/\n/g, " | "));
    }
    console.warn("QMLCHECK END");
  }
}
"@ | Set-Content "$dst\zz_qmlcheck_$tag.qml" -Encoding utf8
  $log = "$s\$Name.$tag.log"
  $p = Start-Process "$q\qs.exe" -ArgumentList @('-p', "`"$dst\zz_qmlcheck_$tag.qml`"") -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError "$log.err"
  $t = 0; $done = $false
  while (-not $p.HasExited -and $t -lt 400) {
    Start-Sleep 1; $t++
    if ((Get-Content $log, "$log.err" -Raw -EA SilentlyContinue) -cmatch 'QMLCHECK END') { $done = $true; break }
  }
  if (-not $p.HasExited) { $p.Kill() }
  if (-not $done) { $done = (Get-Content $log, "$log.err" -Raw -EA SilentlyContinue) -cmatch 'QMLCHECK END' }
  $fail = [ordered]@{}
  Get-Content $log, "$log.err" -EA SilentlyContinue | Select-String -CaseSensitive 'QMLCHECK FAIL (\S+) :: (.*)' | ForEach-Object {
    $fail[$_.Matches[0].Groups[1].Value] = ($_.Matches[0].Groups[2].Value -replace 'file:///[^ ]*?aether-qmlcheck/[^/]+/', '')
  }
  @{ Fail = $fail; Done = $done }
}

$files = [Collections.Generic.List[string]]::new(); $probeOf = @{}
foreach ($f in @(Get-ChildItem $dst -Recurse -Filter *.qml)) {
  $rel = $f.FullName.Substring($dst.Length + 1).Replace('\', '/')
  if ([IO.File]::ReadAllText($f.FullName) -match '(?m)^pragma Singleton\s*$') {
    $probe = Join-Path $f.DirectoryName ("zz_probe_" + $f.BaseName + ".qml")
    "import QtQuick`nQtObject { readonly property var probe: $($f.BaseName) }" | Set-Content $probe -Encoding utf8
    $probeOf[$rel] = $probe.Substring($dst.Length + 1).Replace('\', '/')
    $files.Add($probeOf[$rel])
  }
  $files.Add($rel)
}

$r = Invoke-QmlCompile $files 'all'
if (-not $r.Done) { "QMLCHECK ABORTED: qs exited or timed out before the end (see $s\$Name.all.log)"; exit 2 }
$fail = $r.Fail
foreach ($k in @($fail.Keys)) {
  if ($probeOf.ContainsKey($k) -and $fail[$k] -match 'non composite singleton type') {
    $again = Invoke-QmlCompile @($probeOf[$k], $k) 'retry'
    if ($again.Done -and -not $again.Fail.Contains($k)) { $fail.Remove($k) } elseif ($again.Fail.Contains($k)) { $fail[$k] = $again.Fail[$k] }
  }
}
foreach ($k in $fail.Keys) { $l = "QMLCHECK FAIL $k :: $($fail[$k])"; $l.Substring(0, [Math]::Min(320, $l.Length)) }
"QMLCHECK DONE $($files.Count) files, $($fail.Count) failed"
if ($fail.Count) { exit 1 }
