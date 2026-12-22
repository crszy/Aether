param([string]$cmd, [string]$p1, [string]$p2, [string]$p3, [string]$p4)

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Utf8NoBom([string]$path, [string]$text) {
    $dir = Split-Path -Parent $path
    if ($dir -and -not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($path, $text, $utf8NoBom)
}

function Read-Utf8Clean([string]$path) {
    $raw = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
    return $raw.TrimStart([char]0xFEFF).Trim()
}

function Strip-Machine($obj) {
    if ($obj.PSObject.Properties['wallpapers']) { $obj.PSObject.Properties.Remove('wallpapers') }
    if ($obj.settings) {
        if ($obj.settings.general) {
            $obj.settings.general.PSObject.Properties.Remove('location')
            $obj.settings.general.PSObject.Properties.Remove('avatarPath')
        }
        if ($obj.settings.notifications) {
            $obj.settings.notifications.PSObject.Properties.Remove('soundFile')
        }
        $obj.settings.PSObject.Properties.Remove('wallpaperDir')
        $obj.settings.PSObject.Properties.Remove('wallpaper_dir')
        $obj.settings.PSObject.Properties.Remove('screenshotDir')
    }
    return $obj
}

function Get-PresetsJson([string]$dir) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $objs = @()
    Get-ChildItem $dir -Filter "*.json" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | ForEach-Object {
        try {
            $r = Read-Utf8Clean $_.FullName
            if (-not $r.StartsWith("{")) { return }
            $id = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
            if ($r -notmatch '"id"\s*:') {
                $r = $r -replace '^\{', "{`"id`":`"$id`","
            }
            $objs += $r
        } catch {}
    }
    if ($objs.Count -eq 0) { return "[]" }
    return "[" + ($objs -join ",") + "]"
}

function Build-CompositePreview($presetsDir, $id, $jsonStr) {
    Add-Type -AssemblyName System.Drawing
    $data = $jsonStr | ConvertFrom-Json
    $snap = $data.snapshot
    $w = if ($snap -and $snap.width -gt 0) { [int]$snap.width } else { 1920 }
    $h = if ($snap -and $snap.height -gt 0) { [int]$snap.height } else { 1080 }
    $scrName = if ($snap -and $snap.screen) { [string]$snap.screen } else { "" }

    $bmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.Clear([System.Drawing.Color]::FromArgb(255, 24, 24, 37))

    $wpPath = $null
    if ($data.wallpapers) {
        $prop = if ($scrName) { $data.wallpapers.PSObject.Properties[$scrName] } else { $null }
        if (-not $prop) { $prop = $data.wallpapers.PSObject.Properties | Select-Object -First 1 }
        if ($prop -and $prop.Value) {
            $wpPath = ([string]$prop.Value) -replace '^file:///', '' -replace '/', '\'
        }
    }

    if ($wpPath -and (Test-Path $wpPath)) {
        try {
            $wpImg = [System.Drawing.Image]::FromFile($wpPath)
            $scale = [Math]::Max($w / $wpImg.Width, $h / $wpImg.Height)
            $drawW = [int][Math]::Round($wpImg.Width * $scale)
            $drawH = [int][Math]::Round($wpImg.Height * $scale)
            $drawX = [int][Math]::Round(($w - $drawW) / 2.0)
            $drawY = [int][Math]::Round(($h - $drawH) / 2.0)
            $g.DrawImage($wpImg, $drawX, $drawY, $drawW, $drawH)
            $wpImg.Dispose()
        } catch {}
    }

    if ($snap) {
        foreach ($layerKey in @("widgets", "bar", "dock")) {
            $layer = $snap.PSObject.Properties[$layerKey].Value
            if ($layer -and $layer.file) {
                $layerPath = Join-Path $presetsDir $layer.file
                if (Test-Path $layerPath) {
                    try {
                        $layerImg = [System.Drawing.Image]::FromFile($layerPath)
                        $lx = [int][Math]::Round($layer.x)
                        $ly = [int][Math]::Round($layer.y)
                        $lw = if ($layer.w -gt 0) { [int][Math]::Round($layer.w) } else { $layerImg.Width }
                        $lh = if ($layer.h -gt 0) { [int][Math]::Round($layer.h) } else { $layerImg.Height }
                        $g.DrawImage($layerImg, $lx, $ly, $lw, $lh)
                        $layerImg.Dispose()
                    } catch {}
                }
            }
        }
    }

    $fullPng = Join-Path $presetsDir ($id + "_full.png")
    $bmp.Save($fullPng, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose()
    $bmp.Dispose()
}

switch ($cmd) {
    "list" {
        Get-PresetsJson $p1
    }
    "save" {
        New-Item -ItemType Directory -Path $p1 -Force | Out-Null
        $jsonStr = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($p4)).TrimStart([char]0xFEFF).Trim()
        $id = [System.IO.Path]::GetFileNameWithoutExtension($p3)
        if ($jsonStr -notmatch '"id"\s*:') {
            $jsonStr = $jsonStr -replace '^\{', "{`"id`":`"$id`","
        }
        $wMap = @{}
        if (Test-Path $p2) {
            Get-ChildItem $p2 -Directory | ForEach-Object {
                $lf = Join-Path $_.FullName "layout.json"
                if (Test-Path $lf) {
                    $wMap[$_.Name] = Read-Utf8Clean $lf
                }
            }
        }
        if ($wMap.Count -gt 0) {
            $wPairs = $wMap.GetEnumerator() | ForEach-Object { "`"$($_.Key)`":$($_.Value)" }
            $jsonStr = $jsonStr -replace '\}$', ",`"widgets`":{$($wPairs -join ',')}}"
        }
        Write-Utf8NoBom $p3 $jsonStr
        try {
            Build-CompositePreview -presetsDir $p1 -id $id -jsonStr $jsonStr
        } catch {}
        Get-PresetsJson $p1
    }
    "widgets" {
        if (Test-Path $p3) {
            try {
                $id = [System.IO.Path]::GetFileNameWithoutExtension($p3)
                $layerJson = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($p4)).TrimStart([char]0xFEFF).Trim()
                $raw = Read-Utf8Clean $p3
                if ($raw -match '"snapshot"\s*:\s*\{') {
                    $raw = $raw -replace '("snapshot"\s*:\s*\{)', "`$1`"widgets`":$layerJson,"
                    Write-Utf8NoBom $p3 $raw
                }
                Build-CompositePreview -presetsDir $p1 -id $id -jsonStr $raw
            } catch {}
        }
        Get-PresetsJson $p1
    }
    "delete" {
        Remove-Item $p3 -Force -ErrorAction SilentlyContinue
        $base = [System.IO.Path]::GetFileNameWithoutExtension($p3)
        Get-ChildItem $p1 -Filter "${base}_*.png" -ErrorAction SilentlyContinue | Remove-Item -Force
        Get-PresetsJson $p1
    }
    "export" {
        if (Test-Path $p1) {
            $dir = Split-Path -Parent $p2
            if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            $raw = Read-Utf8Clean $p1
            Write-Utf8NoBom $p2 ($raw + "`n")
        }
    }
    "import" {
        if (Test-Path $p1) {
            New-Item -ItemType Directory -Path $p2 -Force | Out-Null
            $obj = (Read-Utf8Clean $p1) | ConvertFrom-Json
            $obj = Strip-Machine $obj
            $id = [System.IO.Path]::GetFileNameWithoutExtension($p1)
            if (-not $obj.id) {
                $obj | Add-Member -NotePropertyName "id" -NotePropertyValue $id -Force
            }
            $dest = Join-Path $p2 ($id + ".json")
            Write-Utf8NoBom $dest ($obj | ConvertTo-Json -Depth 20 -Compress)
        }
        Get-PresetsJson $p2
    }
    "copy" {
        $cleanPath = $p1 -replace '^file:///', ''
        if (Test-Path $cleanPath) {
            Read-Utf8Clean $cleanPath | Set-Clipboard
        }
    }
    "apply_settings" {
        $cleanPath = $p1 -replace '^file:///', ''
        $jsonStr = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($p2)).TrimStart([char]0xFEFF).Trim()
        Write-Utf8NoBom $cleanPath ($jsonStr + "`n")
    }
    "layout" {
        Write-Utf8NoBom (Join-Path $p1 "layout.json") $p2
    }
    "skip_confirm" {
        Write-Utf8NoBom $p1 "1"
    }
}