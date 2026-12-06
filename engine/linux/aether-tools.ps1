# Windows stand-ins for the Linux desktop tools Quickshell shells run (grim, wl-copy, wl-paste, notify-send, xdg-open,
# zenity, kdialog).
# The engine puts this folder first on PATH for every program a config starts and runs these through Git's sh, so a
# shell ported from Linux takes screenshots, copies, pastes and notifies without any change to its scripts.
# Each tool here is a small sh script that runs:  aether-tools.ps1 <tool> <its arguments>
# Screens: the engine passes the config's own screens (Qt names, the ones screen.name gives) in AETHER_SCREENS as
#   name|lx,ly,lw,lh|px,py,pw,ph;...   (logical geometry | physical pixels)
# no param() block: PowerShell would take grim's -o / -g for its own parameters
$Tool = if ($args.Count) { [string]$args[0] } else { '' }
$Rest = @(if ($args.Count -gt 1) { $args[1..($args.Count - 1)] | ForEach-Object { [string]$_ } })
$ErrorActionPreference = 'Stop'

Add-Type -Namespace AetherTools -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowExW(IntPtr parent, IntPtr after, string cls, string title);
[DllImport("user32.dll")] public static extern IntPtr SendMessageTimeoutW(IntPtr hwnd, uint msg, IntPtr wParam, ref COPYDATASTRUCT lParam, uint flags, uint timeout, out IntPtr result);
[StructLayout(LayoutKind.Sequential)] public struct COPYDATASTRUCT { public IntPtr dwData; public int cbData; public IntPtr lpData; }
'@

function Get-Screens {
    $list = @()
    foreach ($s in "$env:AETHER_SCREENS".Split(';')) {
        $p = $s.Split('|')
        if ($p.Count -lt 3) { continue }
        $l = @($p[1].Split(',') | ForEach-Object { [double]$_ })
        $n = @($p[2].Split(',') | ForEach-Object { [int]$_ })
        $list += [pscustomobject]@{ name = $p[0]; lx = $l[0]; ly = $l[1]; lw = $l[2]; lh = $l[3]; px = $n[0]; py = $n[1]; pw = $n[2]; ph = $n[3] }
    }
    if (-not $list.Count) {   # not started by the engine: the Windows monitors, at 1:1
        Add-Type -AssemblyName System.Windows.Forms
        foreach ($m in [System.Windows.Forms.Screen]::AllScreens) {
            $b = $m.Bounds
            $list += [pscustomobject]@{ name = $m.DeviceName.TrimStart('\', '.'); lx = $b.X; ly = $b.Y; lw = $b.Width; lh = $b.Height; px = $b.X; py = $b.Y; pw = $b.Width; ph = $b.Height }
        }
    }
    return $list
}

# a logical point -> physical pixels, by the screen it is on; also that screen's physical pixels per logical one
function To-Physical($screens, [double]$x, [double]$y) {
    $s = $screens | Where-Object { $x -ge $_.lx -and $x -lt ($_.lx + $_.lw) -and $y -ge $_.ly -and $y -lt ($_.ly + $_.lh) } | Select-Object -First 1
    if (-not $s) { $s = $screens | Sort-Object { [math]::Abs($x - $_.lx) + [math]::Abs($y - $_.ly) } | Select-Object -First 1 }
    $k = if ($s.lw) { $s.pw / $s.lw } else { 1 }
    return @([int][math]::Round($s.px + ($x - $s.lx) * $k), [int][math]::Round($s.py + ($y - $s.ly) * $k), $k)
}

function Grab([int]$x, [int]$y, [int]$w, [int]$h, [double]$scale, [string]$file) {
    Add-Type -AssemblyName System.Drawing
    $bmp = New-Object Drawing.Bitmap $w, $h
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, (New-Object Drawing.Size $w, $h))
    $g.Dispose()
    if ($scale -and $scale -ne 1) {
        $sw = [math]::Max(1, [int]($w * $scale)); $sh = [math]::Max(1, [int]($h * $scale))
        $small = New-Object Drawing.Bitmap $bmp, $sw, $sh
        $bmp.Dispose(); $bmp = $small
    }
    $fmt = if ($file -match '\.jpe?g$') { [Drawing.Imaging.ImageFormat]::Jpeg } else { [Drawing.Imaging.ImageFormat]::Png }
    $bmp.Save($file, $fmt)
    $bmp.Dispose()
}

switch ($Tool) {
    'grim' {
        # grim [-o output] [-g "x,y wxh"] [-s scale] [-t png|jpeg] [-c] [file]   (file "-": stdout, done by the sh script)
        [void][AetherTools.Native]::SetProcessDpiAwarenessContext([IntPtr]-4)   # physical pixels
        $out = ''; $geom = ''; $scale = 0; $file = ''
        for ($i = 0; $i -lt $Rest.Count; $i++) {
            switch -regex ($Rest[$i]) {
                '^-o$' { $out = $Rest[++$i] }
                '^-g$' { $geom = $Rest[++$i] }
                '^-s$' { $scale = [double]$Rest[++$i] }
                '^-[tql]$' { $i++ }
                '^-.' { }
                default { $file = $Rest[$i] }
            }
        }
        if (-not $file) { $file = Join-Path (Get-Location) ("{0:yyyyMMdd_HHh_mmm_ss}_grim.png" -f (Get-Date)) }
        $screens = @(Get-Screens)
        if ($geom) {
            if ($geom -notmatch '^\s*(-?[\d.]+),(-?[\d.]+)\s+([\d.]+)x([\d.]+)') { [Console]::Error.WriteLine("grim: bad geometry $geom"); exit 1 }
            $gx = [double]$Matches[1]; $gy = [double]$Matches[2]
            $a = To-Physical $screens $gx $gy
            Grab $a[0] $a[1] ([math]::Max(1, [int][math]::Round([double]$Matches[3] * $a[2]))) ([math]::Max(1, [int][math]::Round([double]$Matches[4] * $a[2]))) $scale $file
        } elseif ($out) {
            $want = $out.TrimStart('\', '.')
            $s = $screens | Where-Object { $_.name -eq $out -or $_.name.TrimStart('\', '.') -eq $want } | Select-Object -First 1
            if (-not $s) { [Console]::Error.WriteLine("grim: no output $out"); exit 1 }
            Grab $s.px $s.py $s.pw $s.ph $scale $file
        } else {
            $x0 = ($screens | Measure-Object px -Minimum).Minimum; $y0 = ($screens | Measure-Object py -Minimum).Minimum
            $x1 = ($screens | ForEach-Object { $_.px + $_.pw } | Measure-Object -Maximum).Maximum
            $y1 = ($screens | ForEach-Object { $_.py + $_.ph } | Measure-Object -Maximum).Maximum
            Grab $x0 $y0 ($x1 - $x0) ($y1 - $y0) $scale $file
        }
    }
    'wl-copy' {
        # wl-copy [--type T] [-n] [--clear] [-p] [text...] ; stdin comes in a file the sh script wrote (first argument)
        $in = $Rest[0]; $type = ''; $trim = $false; $text = @()
        for ($i = 1; $i -lt $Rest.Count; $i++) {
            switch -regex ($Rest[$i]) {
                '^(-t|--type)$' { $type = $Rest[++$i] }
                '^--type=(.*)$' { $type = $Matches[1] }
                '^(-n|--trim-newline)$' { $trim = $true }
                '^(-c|--clear)$' { Set-Clipboard -Value $null; exit 0 }
                '^(-p|--primary)$' { exit 0 }   # Windows has no primary selection
                '^(-o|--paste-once|-f|--foreground|-r|--regular|-v|--version|--)$' { }
                '^-' { }
                default { $text += $Rest[$i] }
            }
        }
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        if ($text.Count) { $s = $text -join ' '; if (-not $trim) { $s += "`n" } }
        else {
            $bytes = [IO.File]::ReadAllBytes($in)
            $isImage = $type -like 'image/*' -or ($bytes.Count -gt 8 -and $bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50 -and $bytes[2] -eq 0x4E -and $bytes[3] -eq 0x47) -or
                ($bytes.Count -gt 3 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xD8)
            if ($isImage) {
                $img = [Drawing.Image]::FromFile($in)
                $data = New-Object Windows.Forms.DataObject
                $data.SetImage($img)
                $png = New-Object IO.MemoryStream (, $bytes)
                $data.SetData('PNG', $false, $png)   # keeps transparency for apps that read it
                [Windows.Forms.Clipboard]::SetDataObject($data, $true)
                $img.Dispose()
                exit 0
            }
            $s = [Text.Encoding]::UTF8.GetString($bytes)
            if ($trim) { $s = $s.TrimEnd("`r", "`n") }
        }
        if ($s -eq '') { Set-Clipboard -Value $null } else { [Windows.Forms.Clipboard]::SetText($s) }
    }
    'wl-paste' {
        # wl-paste [-n] [-l] [--type T] ; writes into the file the sh script prints (first argument)
        $outFile = $Rest[0]; $type = ''; $trim = $false; $list = $false
        for ($i = 1; $i -lt $Rest.Count; $i++) {
            switch -regex ($Rest[$i]) {
                '^(-t|--type)$' { $type = $Rest[++$i] }
                '^--type=(.*)$' { $type = $Matches[1] }
                '^(-n|--no-newline)$' { $trim = $true }
                '^(-l|--list-types)$' { $list = $true }
                '^(-p|--primary)$' { exit 1 }
            }
        }
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        if ($list) {
            $types = @()
            if ([Windows.Forms.Clipboard]::ContainsImage()) { $types += 'image/png' }
            if ([Windows.Forms.Clipboard]::ContainsText()) { $types += 'text/plain;charset=utf-8', 'text/plain', 'UTF8_STRING', 'STRING', 'TEXT' }
            if ([Windows.Forms.Clipboard]::ContainsFileDropList()) { $types += 'text/uri-list' }
            if (-not $types.Count) { exit 1 }
            [IO.File]::WriteAllText($outFile, ($types -join "`n") + "`n")
            exit 0
        }
        if ($type -like 'image/*' -or ($type -eq '' -and -not [Windows.Forms.Clipboard]::ContainsText() -and [Windows.Forms.Clipboard]::ContainsImage())) {
            $img = [Windows.Forms.Clipboard]::GetImage()
            if (-not $img) { [Console]::Error.WriteLine('Nothing is copied'); exit 1 }
            $img.Save($outFile, [Drawing.Imaging.ImageFormat]::Png)
            exit 0
        }
        if ($type -eq 'text/uri-list' -and [Windows.Forms.Clipboard]::ContainsFileDropList()) {
            $s = (@([Windows.Forms.Clipboard]::GetFileDropList()) | ForEach-Object { ([Uri]$_).AbsoluteUri }) -join "`n"
        } else {
            $s = [Windows.Forms.Clipboard]::GetText()
            if (-not $s) { [Console]::Error.WriteLine('Nothing is copied'); exit 1 }
            $s = $s -replace "`r`n", "`n"
        }
        if (-not $trim -and -not $s.EndsWith("`n")) { $s += "`n" }
        [IO.File]::WriteAllText($outFile, $s, (New-Object Text.UTF8Encoding $false))
    }
    'notify-send' {
        # to the running shell's notification server (its popups, like on Linux), else a Windows notification
        $takes = 'u|t|a|i|c|h|A|r'; $longTakes = 'urgency|expire-time|app-name|icon|category|hint|action|replace-id'
        $flags = @(); $pos = @()
        for ($i = 0; $i -lt $Rest.Count; $i++) {
            $a = $Rest[$i]
            if ($a -eq '--') { $pos += $Rest[($i + 1)..($Rest.Count - 1)]; break }
            if ($a -match "^--($longTakes)$") { $flags += $a, $Rest[++$i]; continue }
            if ($a -match "^-($takes)$") { $flags += $a, $Rest[++$i]; continue }
            if ($a -match '^-(-.+|.+)') { $flags += $a; continue }
            $pos += $a
        }
        $summary = if ($pos.Count) { $pos[0] } else { '' }
        $body = if ($pos.Count -gt 1) { $pos[1] } else { '' }
        $bus = [AetherTools.Native]::FindWindowExW([IntPtr]-3, [IntPtr]::Zero, 'QuickshellNotificationBus', $null)
        if ($bus -ne [IntPtr]::Zero) {
            $json = ConvertTo-Json -Compress -InputObject (@($summary, $body) + $flags)
            $bytes = [Text.Encoding]::UTF8.GetBytes($json)
            $mem = [Runtime.InteropServices.Marshal]::AllocHGlobal($bytes.Count)
            [Runtime.InteropServices.Marshal]::Copy($bytes, 0, $mem, $bytes.Count)
            $cd = New-Object AetherTools.Native+COPYDATASTRUCT
            $cd.dwData = [IntPtr]0x514e5331; $cd.cbData = $bytes.Count; $cd.lpData = $mem
            $res = [IntPtr]::Zero
            $ok = [AetherTools.Native]::SendMessageTimeoutW($bus, 0x004A, [IntPtr]::Zero, [ref]$cd, 0x0003, 2000, [ref]$res)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($mem)
            if ($ok -ne [IntPtr]::Zero -and $res -ne [IntPtr]::Zero) {
                if ($flags -contains '-p' -or $flags -contains '--print-id') { [Console]::Out.WriteLine("$res") }
                exit 0
            }
        }
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom, ContentType = WindowsRuntime]
        $esc = { param($t) [Security.SecurityElement]::Escape(($t -replace '<[^>]+>', '')) }
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $xml.LoadXml("<toast><visual><binding template=`"ToastGeneric`"><text>$(& $esc $summary)</text><text>$(& $esc $body)</text></binding></visual></toast>")
        $app = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($app).Show((New-Object Windows.UI.Notifications.ToastNotification $xml))
    }
    'xdg-open' {
        if (-not $Rest.Count) { exit 1 }
        $t = $Rest[0]
        if ($t -match '^file://(/?)([A-Za-z]:.*)$') { $t = [Uri]::UnescapeDataString($Matches[2]) }
        elseif ($t -match '^/([A-Za-z])/(.*)$') { $t = "$($Matches[1]):/$($Matches[2])" }   # a Git-sh path (/c/Users/...)
        Start-Process $t
    }
    { $_ -in 'zenity', 'kdialog' } {
        # The dialogs a shell's scripts ask for (pick a picture, a folder, a yes/no), as Windows dialogs. Paths go
        # out as C:/... with / slashes, one per line (or joined by zenity's --separator); Cancel exits 1, like them.
        Add-Type -AssemblyName System.Windows.Forms
        [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
        $win = { param($p) if ($p -match '^/([A-Za-z])(/.*)?$') { "$($Matches[1]):$(if ($Matches[2]) { $Matches[2] } else { '/' })" } else { $p } }
        $mode = ''; $title = ''; $start = ''; $text = ''; $value = ''; $multiple = $false; $sep = '|'; $filters = @()
        $pos = @()
        for ($i = 0; $i -lt $Rest.Count; $i++) {
            $a = $Rest[$i]
            $v = $null
            if ($a -match '^(--[\w-]+)=(.*)$') { $a = $Matches[1]; $v = $Matches[2] }
            $next = { if ($null -ne $v) { $v } elseif ($i + 1 -lt $Rest.Count) { $script:i++; $Rest[$script:i] } else { '' } }
            switch -regex ($a) {
                '^--title$' { $title = & $next }
                # zenity
                '^--file-selection$' { if (-not $mode) { $mode = 'open' } }
                '^--directory$' { $mode = 'dir' }
                '^--save$' { $mode = 'save' }
                '^--multiple$' { $multiple = $true }
                '^--separator$' { $sep = & $next }
                '^--filename$' { $start = & $next }
                '^--file-filter$' { $filters += , (& $next) }
                '^--(question|info|error|warning)$' { $mode = $Matches[1] }
                '^--entry$' { $mode = 'entry' }
                '^--text$' { $text = & $next }
                '^--entry-text$' { $value = & $next }
                # kdialog
                '^--getopenfilename$' { $mode = 'open'; $pos = @() }
                '^--getopenurl$' { $mode = 'open'; $pos = @() }
                '^--getsavefilename$' { $mode = 'save'; $pos = @() }
                '^--getexistingdirectory$' { $mode = 'dir'; $pos = @() }
                '^--yesno$' { $mode = 'question'; $text = & $next }
                '^--(warningyesno|warningcontinuecancel)$' { $mode = 'question'; $text = & $next }
                '^--msgbox$' { $mode = 'info'; $text = & $next }
                '^--(error|sorry|detailederror)$' { $mode = 'error'; $text = & $next }
                '^--inputbox$' { $mode = 'entry'; $text = & $next; $pos = @() }
                '^-' { }
                default { $pos += $a }
            }
        }
        if ($Tool -eq 'kdialog' -and $pos.Count) {
            if ($mode -eq 'entry') { $value = $pos[0] }
            else {
                $start = $pos[0]
                if ($pos.Count -gt 1) { $filters += , $pos[1] }
            }
        }
        # File choosers: Aether Files' own chooser (Thunar-style) instead of the Windows dialog, when it is installed.
        # AETHER_CHOOSER=windows keeps the Windows one.
        $af = Join-Path $env:LOCALAPPDATA 'AetherShell\aether-files\aether-files.exe'
        if ($mode -in 'open', 'save', 'dir' -and (Test-Path $af) -and $env:AETHER_CHOOSER -ne 'windows') {
            $argv = @('--pick', $mode)
            if ($multiple -and $mode -eq 'open') { $argv += '--multiple' }
            if ($title) { $argv += '--title', $title }
            $s = & $win $start
            if ($s) { $argv += '--start', ($s -replace '/', '\') }
            foreach ($f in $filters) {
                foreach ($one in ($f -split "`n")) {
                    $name = ''; $globs = ''
                    if ($Tool -eq 'zenity' -and $one -match '^\s*(.*?)\s*\|\s*(.+)$') { $name = $Matches[1]; $globs = $Matches[2] }
                    elseif ($one -match '^\s*(.+?)\s*\|\s*(.*)$') { $globs = $Matches[1]; $name = $Matches[2] }
                    elseif ($one -match '^\s*(.*?)\s*\((.+)\)\s*$') { $name = $Matches[1]; $globs = $Matches[2] }
                    elseif ($one -match '\*') { $globs = $one }
                    $g = @($globs -split '\s+' | Where-Object { $_ -match '\*' } | ForEach-Object { $_.ToLower() } | Select-Object -Unique)
                    if ($g.Count) { if (-not $name) { $name = 'Files' }; $argv += '--filter', "$name|$($g -join ';')" }
                }
            }
            $tmp = [IO.Path]::Combine([IO.Path]::GetTempPath(), "aether-pick-$PID.txt")
            $argv += '--out', $tmp
            # quote each argument for the command line (paths and titles have spaces)
            $line = ($argv | ForEach-Object { $q = $_ -replace '"', '\"'; if ($q -match '\\$') { $q += '\' }; '"' + $q + '"' }) -join ' '
            $p = Start-Process -FilePath $af -ArgumentList $line -PassThru -Wait
            if ($p.ExitCode -ne 0 -or -not (Test-Path $tmp)) { Remove-Item $tmp -ErrorAction SilentlyContinue; exit 1 }
            $out = @([IO.File]::ReadAllLines($tmp, [Text.Encoding]::UTF8) | Where-Object { $_ } | ForEach-Object { $_ -replace '\\', '/' })
            Remove-Item $tmp -ErrorAction SilentlyContinue
            if (-not $out.Count) { exit 1 }
            [Console]::Out.Write((($out -join $(if ($Tool -eq 'zenity' -and $mode -eq 'open') { $sep } else { "`n" }))) + "`n")
            exit 0
        }
        # a topmost owner, so the dialog comes up in front of the shell
        $owner = New-Object Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false; Opacity = 0; StartPosition = 'CenterScreen'; Size = '1,1' }
        $owner.Show(); $owner.Activate()
        $ok = [Windows.Forms.DialogResult]::OK
        switch ($mode) {
            { $_ -in 'open', 'save' } {
                $d = if ($mode -eq 'open') { New-Object Windows.Forms.OpenFileDialog } else { New-Object Windows.Forms.SaveFileDialog }
                if ($title) { $d.Title = $title }
                if ($mode -eq 'open') { $d.Multiselect = $multiple }
                $start = & $win $start
                if ($start) {
                    $s = $start -replace '/', '\'
                    if ([IO.Directory]::Exists($s)) { $d.InitialDirectory = $s }
                    else {
                        $dirPart = [IO.Path]::GetDirectoryName($s)
                        if ($dirPart -and [IO.Directory]::Exists($dirPart)) { $d.InitialDirectory = $dirPart }
                        $leaf = [IO.Path]::GetFileName($s)
                        if ($leaf -and $leaf -notmatch '[*?]') { $d.FileName = $leaf }
                    }
                } elseif ([IO.Directory]::Exists([Environment]::GetFolderPath('MyPictures'))) {
                    $d.InitialDirectory = [Environment]::GetFolderPath('MyPictures')
                }
                # zenity "Name | *.a *.b", kdialog "*.a *.b|Name" or "Name (*.a *.b)"; mime types (image/png) -> all files
                $parts = @()
                foreach ($f in $filters) {
                    foreach ($one in ($f -split "`n")) {
                        $name = ''; $globs = ''
                        if ($Tool -eq 'zenity' -and $one -match '^\s*(.*?)\s*\|\s*(.+)$') { $name = $Matches[1]; $globs = $Matches[2] }
                        elseif ($one -match '^\s*(.+?)\s*\|\s*(.*)$') { $globs = $Matches[1]; $name = $Matches[2] }
                        elseif ($one -match '^\s*(.*?)\s*\((.+)\)\s*$') { $name = $Matches[1]; $globs = $Matches[2] }
                        elseif ($one -match '\*') { $globs = $one }
                        $g = @($globs -split '\s+' | Where-Object { $_ -match '\*' } | ForEach-Object { $_.ToLower() } | Select-Object -Unique)
                        if ($g.Count) { if (-not $name) { $name = 'Files' }; $parts += "$name|$($g -join ';')" }
                    }
                }
                $parts += 'All files|*.*'
                $d.Filter = $parts -join '|'
                if ($d.ShowDialog($owner) -ne $ok) { exit 1 }
                $names = if ($mode -eq 'open' -and $multiple) { $d.FileNames } else { @($d.FileName) }
                $out = @($names | ForEach-Object { $_ -replace '\\', '/' })
                [Console]::Out.Write((($out -join $(if ($Tool -eq 'zenity') { $sep } else { "`n" }))) + "`n")
            }
            'dir' {
                $d = New-Object Windows.Forms.FolderBrowserDialog
                if ($title) { $d.Description = $title }
                $start = & $win $start
                if ($start -and [IO.Directory]::Exists(($start -replace '/', '\'))) { $d.SelectedPath = $start -replace '/', '\' }
                if ($d.ShowDialog($owner) -ne $ok) { exit 1 }
                [Console]::Out.Write(($d.SelectedPath -replace '\\', '/') + "`n")
            }
            'question' {
                $r = [Windows.Forms.MessageBox]::Show($owner, $text, $(if ($title) { $title } else { 'Question' }), 'YesNo', 'Question')
                if ($r -ne [Windows.Forms.DialogResult]::Yes) { exit 1 }
            }
            { $_ -in 'info', 'warning', 'error' } {
                $icon = @{ info = 'Information'; warning = 'Warning'; error = 'Error' }[$mode]
                [void][Windows.Forms.MessageBox]::Show($owner, $text, $(if ($title) { $title } else { $icon }), 'OK', $icon)
            }
            'entry' {
                Add-Type -AssemblyName Microsoft.VisualBasic
                $r = [Microsoft.VisualBasic.Interaction]::InputBox($text, $title, $value)
                if ($r -eq '') { exit 1 }
                [Console]::Out.Write($r + "`n")
            }
            default { [Console]::Error.WriteLine("aether-tools: $Tool $($Rest -join ' '): not a dialog Aether has"); exit 2 }
        }
        $owner.Close()
    }
    default { [Console]::Error.WriteLine("aether-tools: unknown tool $Tool"); exit 2 }
}
exit 0
