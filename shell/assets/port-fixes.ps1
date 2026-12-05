# Port-Fixes <config dir>: the Windows fixes every Linux Quickshell shell needs, learned from the shells ported so far
# (DMS, Noctalia, end-4, Zenith, Ryoku, ambxst, nucleus; the same ones as ports/shellport/lib.js common(), for a
# standalone config). Each is safe to run again: a fixed file is left as it is. Returns how many changes it made and
# prints one line per kind of fix. Dot-source it: port-shell.ps1, and install-config.ps1 after updating a ported config.
# Not here (they need a person): name clashes with Qt's own types, Linux-only programs started with sh/exec - the
# check after a port lists what is left.
function Port-Fixes([string]$dir) {
    $utf8 = New-Object Text.UTF8Encoding $false
    # WlrLayershell properties Windows' layer shell has; any other one (like focusable) is an unknown property there
    $layerOk = 'layer|namespace|keyboardFocus|margins|exclusiveZone|exclusionMode|anchors|screen'
    $fixes = @(
        @{ why = 'HOME is not set on Windows: fall back to USERPROFILE, with / slashes'
           find = 'Quickshell\.env\(\s*"HOME"\s*\)(?!\s*\|\|)'
           repl = '((Quickshell.env("HOME") || Quickshell.env("USERPROFILE") || "").split("\\").join("/"))' },
        @{ why = '"file://" + a Windows path (C:/...) needs file:///'
           find = '(["''`])file://(?!/)'
           repl = '${1}file:///' },
        @{ why = 'no /tmp on Windows: the temp folder'
           find = '(?<![\w/])"/tmp/'
           repl = '(Quickshell.env("TEMP") || "").split("\\").join("/") + "/'
           qmlOnly = $true },
        @{ why = 'mkdir -p (a Linux program) -> Quickshell.Windows FsUtils.makePath'
           find = 'Quickshell\.execDetached\(\s*\[\s*"mkdir"\s*,\s*"-p"\s*,\s*([^\],]+)\]\s*\)'
           repl = 'WinFs.FsUtils.makePath($1)'
           import = 'import Quickshell.Windows as WinFs'
           uses = 'WinFs.FsUtils.'
           qmlOnly = $true },
        @{ why = 'setpriv --pdeathsig (Linux only): Aether already ends a Process with the shell'
           find = '"setpriv"\s*,\s*"--pdeathsig"\s*,\s*"\w+"\s*,\s*'
           repl = '' },
        @{ why = 'WlrLayershell properties Windows does not have'
           find = "(?m)^[ \t]*WlrLayershell\.(?!(?:$layerOk)\b)\w+\s*:[^{\r\n]*\r?\n"
           repl = '' },
        @{ why = 'import "File.qml" is not a valid import (same-folder types need none)'
           find = '(?m)^[ \t]*import\s+"[^"]+\.qml"\s*;?[ \t]*\r?\n'
           repl = '' }
    )
    $count = @{}
    $files = Get-ChildItem -LiteralPath $dir -Recurse -File -Include *.qml, *.js -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\(\.git|\.aether|node_modules)\\' }
    foreach ($f in $files) {
        $text = [IO.File]::ReadAllText($f.FullName)
        $orig = $text
        $isQml = $f.Extension -eq '.qml'
        foreach ($x in $fixes) {
            if ($x.qmlOnly -and -not ($isQml -and $text -match '(?m)^import Quickshell\s*$')) { continue }
            $hits = [regex]::Matches($text, $x.find).Count
            if ($hits) { $text = [regex]::Replace($text, $x.find, $x.repl) }
            # the import whenever the fix's code is there (also repairs a file an older port fixed without it)
            if ($x.import -and $isQml -and $text.Contains($x.uses) -and -not $text.Contains($x.import)) {
                $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
                $m = [regex]::Match($text, '(?m)^import [^\r\n]+')   # no $: it never matches before \r (CRLF files)
                if ($m.Success) { $text = $text.Insert($m.Index + $m.Length, $nl + $x.import) }
            }
            if (-not $hits) { continue }
            $count[$x.why] = [int]$count[$x.why] + $hits
        }
        if ($text -ne $orig) { [IO.File]::WriteAllText($f.FullName, $text, $utf8) }
    }
    $total = 0
    foreach ($k in $count.Keys) { Write-Host "Windows fix ($($count[$k])x): $k"; $total += $count[$k] }
    return $total
}
