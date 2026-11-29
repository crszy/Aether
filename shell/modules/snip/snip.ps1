# Snip helper for Windows. Two modes:
#   -Mode grab  -X -Y -W -H      capture that screen rectangle to a temp PNG, print its path
#   -Mode crop  -Src <png> -X -Y -W -H
#                                crop the rect out of that PNG, save to Pictures\Aether Snips, copy it,
#                                delete the temp, print the saved path
# GDI only (System.Drawing), no extra modules. Clipboard needs -STA.
param(
    [string]$Mode = "crop",
    [string]$Src = "",
    [int]$X = 0,
    [int]$Y = 0,
    [int]$W = 0,
    [int]$H = 0,
    [string]$Dir = ""
)

Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public class SnipDpi{[DllImport("user32.dll")]public static extern bool SetProcessDPIAware();}'
[void][SnipDpi]::SetProcessDPIAware()

Add-Type -AssemblyName System.Drawing

if ($W -le 0 -or $H -le 0) { Write-Error "empty region"; exit 2 }

if ($Mode -eq "grab") {
    $tmp = Join-Path $env:TEMP ("aether-snip-" + [guid]::NewGuid().ToString("N") + ".png")
    $bmp = New-Object System.Drawing.Bitmap($W, $H)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try { $g.CopyFromScreen($X, $Y, 0, 0, (New-Object System.Drawing.Size($W, $H))) } finally { $g.Dispose() }
    $bmp.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Output $tmp
    exit 0
}

# crop mode
if ([string]::IsNullOrWhiteSpace($Src) -or -not (Test-Path -LiteralPath $Src)) { Write-Error "no source image"; exit 3 }
Add-Type -AssemblyName System.Windows.Forms

$source = [System.Drawing.Image]::FromFile($Src)
$rect = New-Object System.Drawing.Rectangle($X, $Y, [Math]::Min($W, $source.Width - $X), [Math]::Min($H, $source.Height - $Y))
$bmp = New-Object System.Drawing.Bitmap($rect.Width, $rect.Height)
$g = [System.Drawing.Graphics]::FromImage($bmp)
try { $g.DrawImage($source, (New-Object System.Drawing.Rectangle(0, 0, $rect.Width, $rect.Height)), $rect, [System.Drawing.GraphicsUnit]::Pixel) } finally { $g.Dispose() }

if ([string]::IsNullOrWhiteSpace($Dir)) { $Dir = Join-Path ([Environment]::GetFolderPath("MyPictures")) "Aether Snips" }
New-Item -ItemType Directory -Force -Path $Dir | Out-Null
$file = Join-Path $Dir ("snip-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".png")
$bmp.Save($file, [System.Drawing.Imaging.ImageFormat]::Png)

try { [System.Windows.Forms.Clipboard]::SetImage($bmp) } catch { }

$bmp.Dispose()
$source.Dispose()
Remove-Item -LiteralPath $Src -ErrorAction SilentlyContinue
Write-Output $file
