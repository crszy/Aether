param([string]$cmd, [string]$p1, [string]$p2, [string]$p3, [string]$p4)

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
        New-Item -ItemType Directory -Path $p1 -Force | Out-Null
        $items = @()
        Get-ChildItem $p1 -Filter "*.json" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | ForEach-Object {
            try {
                $raw = Get-Content $_.FullName -Raw
                $id = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
                $nameMatch = [regex]::Match($raw, '"name"\s*:\s*"([^"]+)"')
                $name = if ($nameMatch.Success) { $nameMatch.Groups[1].Value } else { $id }
                $createdMatch = [regex]::Match($raw, '"created"\s*:\s*(\d+)')
                $created = if ($createdMatch.Success) { [long]$createdMatch.Groups[1].Value } else { 0 }
                $items += [PSCustomObject]@{
                    id = $id
                    name = $name
                    created = $created
                    rawJson = $raw
                }
            } catch {}
        }
        if ($items.Count -eq 0) {
            "[]"
        } else {
            $objs = $items | ForEach-Object {
                $r = $_.rawJson.Trim()
                if ($r -notmatch '"id"\s*:') {
                    $r = $r -replace '^\{', "{`"id`":`"$($_.id)`","
                }
                $r
            }
            "[" + ($objs -join ",") + "]"
        }
    }
    "save" {
        New-Item -ItemType Directory -Path $p1 -Force | Out-Null
        $jsonStr = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($p4))
        $id = [System.IO.Path]::GetFileNameWithoutExtension($p3)
        if ($jsonStr -notmatch '"id"\s*:') {
            $jsonStr = $jsonStr.Trim() -replace '^\{', "{`"id`":`"$id`","
        }
        $wMap = @{}
        if (Test-Path $p2) {
            Get-ChildItem $p2 -Directory | ForEach-Object {
                $lf = Join-Path $_.FullName "layout.json"
                if (Test-Path $lf) {
                    $wMap[$_.Name] = (Get-Content $lf -Raw).Trim()
                }
            }
        }
        if ($wMap.Count -gt 0) {
            $wPairs = $wMap.GetEnumerator() | ForEach-Object { "`"$($_.Key)`":$($_.Value)" }
            $jsonStr = $jsonStr.Trim() -replace '\}$', ",`"widgets`":{$($wPairs -join ',')}}"
        }
        Set-Content -Path $p3 -Value $jsonStr -Encoding UTF8
        try {
            Build-CompositePreview -presetsDir $p1 -id $id -jsonStr $jsonStr
        } catch {}
    }
    "widgets" {
        if (Test-Path $p3) {
            try {
                $id = [System.IO.Path]::GetFileNameWithoutExtension($p3)
                $layerJson = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($p4))
                $raw = Get-Content $p3 -Raw
                if ($raw -match '"snapshot"\s*:\s*\{') {
                    $raw = $raw -replace '("snapshot"\s*:\s*\{)', "`$1`"widgets`":$layerJson,"
                    Set-Content -Path $p3 -Value $raw -Encoding UTF8
                }
                Build-CompositePreview -presetsDir $p1 -id $id -jsonStr $raw
            } catch {}
        }
    }
    "delete" {
        Remove-Item $p3 -Force -ErrorAction SilentlyContinue
        $base = [System.IO.Path]::GetFileNameWithoutExtension($p3)
        Get-ChildItem $p1 -Filter "${base}_*.png" -ErrorAction SilentlyContinue | Remove-Item -Force
    }
    "export" {
        if (Test-Path $p1) {
            try {
                $obj = Get-Content $p1 -Raw | ConvertFrom-Json
                $obj = Strip-Machine $obj
                Set-Content -Path $p2 -Value ($obj | ConvertTo-Json -Depth 20 -Compress) -Encoding UTF8
            } catch {
                Copy-Item $p1 $p2 -Force
            }
        }
    }
    "import" {
        if (Test-Path $p1) {
            New-Item -ItemType Directory -Path $p2 -Force | Out-Null
            $obj = Get-Content $p1 -Raw | ConvertFrom-Json
            $obj = Strip-Machine $obj
            $id = [System.IO.Path]::GetFileNameWithoutExtension($p1)
            if (-not $obj.id) {
                $obj | Add-Member -NotePropertyName "id" -NotePropertyValue $id -Force
            }
            $dest = Join-Path $p2 ($id + ".json")
            Set-Content -Path $dest -Value ($obj | ConvertTo-Json -Depth 20 -Compress) -Encoding UTF8
        }
    }
    "copy" {
        if (Test-Path $p1) {
            Get-Content -Path $p1 -Raw -Encoding UTF8 | Set-Clipboard
        }
    }
    "layout" {
        New-Item -ItemType Directory -Path $p1 -Force | Out-Null
        Set-Content -Path (Join-Path $p1 "layout.json") -Value $p2 -Encoding UTF8
    }
    "skip_confirm" {
        $dir = Split-Path -Parent $p1
        if ($dir) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Set-Content -Path $p1 -Value "1" -Encoding UTF8
    }
}
