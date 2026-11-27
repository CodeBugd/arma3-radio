<#
  Original artwork for the mod, built from the handheld face that make_radio_ui.ps1 draws (art\radio_hh.png):
    art\preview.png   512x512  Steam Workshop preview (must stay under 1 MB)
    art\logo.png      256x256  launcher logo, converted to mod\logo_ca.paa with ImageToPAA
  Run tools\make_radio_ui.ps1 first.
#>
param([string]$ArmaTools = "C:\Program Files (x86)\Steam\steamapps\common\Arma 3 Tools")
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent $PSScriptRoot
$art = Join-Path $root "art"
$radio = [System.Drawing.Image]::FromFile((Join-Path $art "radio_hh.png"))

function Draw-Art([int]$size, [string]$path, [bool]$withText) {
    $bmp = New-Object System.Drawing.Bitmap $size, $size
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'; $g.TextRenderingHint = 'AntiAliasGridFit'
    $s = $size / 512.0
    # night-olive background with a soft glow behind the radio
    $bg = New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.Point 0, 0), (New-Object System.Drawing.Point 0, $size), ([System.Drawing.Color]::FromArgb(255, 30, 36, 26)), ([System.Drawing.Color]::FromArgb(255, 10, 13, 10))
    $g.FillRectangle($bg, 0, 0, $size, $size)
    $glow = New-Object System.Drawing.Drawing2D.GraphicsPath
    $glow.AddEllipse([float](60 * $s), [float](10 * $s), [float](300 * $s), [float](380 * $s))
    $pg = New-Object System.Drawing.Drawing2D.PathGradientBrush $glow
    $pg.CenterColor = [System.Drawing.Color]::FromArgb(110, 120, 150, 90)
    $pg.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 120, 150, 90))
    $g.FillPath($pg, $glow)

    # the radio (cut at the body: 1:2 image), tilted a little
    $rh = $(if ($withText) { 360 } else { 470 }) * $s
    $rw = $rh / 2
    $cx = $(if ($withText) { 205 } else { 215 }) * $s
    $cy = $(if ($withText) { 200 } else { 256 }) * $s
    $state = $g.Save()
    $g.TranslateTransform([float]$cx, [float]$cy)
    $g.RotateTransform(-8)
    $g.DrawImage($radio, [float](-$rw / 2), [float](-$rh / 2), [float]$rw, [float]$rh)
    $g.Restore($state)

    # radio waves
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(230, 255, 196, 90)), ([float](14 * $s))
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $wx = $(if ($withText) { 300 } else { 330 }) * $s
    $wy = $(if ($withText) { 120 } else { 150 }) * $s
    foreach ($r in 40, 80, 120) {
        $rr = $r * $s
        $g.DrawArc($pen, [float]($wx - $rr), [float]($wy - $rr), [float](2 * $rr), [float](2 * $rr), -50, 100)
    }

    if ($withText) {
        $fam = if ((New-Object System.Drawing.Text.InstalledFontCollection).Families.Name -contains "Bahnschrift SemiBold") { "Bahnschrift SemiBold" } else { "Segoe UI" }
        $title = New-Object System.Drawing.Font $fam, ([float](54 * $s)), ([System.Drawing.FontStyle]::Bold), ([System.Drawing.GraphicsUnit]::Pixel)
        $sub = New-Object System.Drawing.Font $fam, ([float](20 * $s)), ([System.Drawing.FontStyle]::Regular), ([System.Drawing.GraphicsUnit]::Pixel)
        $fmt = New-Object System.Drawing.StringFormat; $fmt.Alignment = 'Center'
        $shadow = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(160, 0, 0, 0))
        $g.DrawString("ARMA 3 RADIO", $title, $shadow, (New-Object System.Drawing.RectangleF ([float](2 * $s)), ([float](398 * $s)), $size, ([float](70 * $s))), $fmt)
        $g.DrawString("ARMA 3 RADIO", $title, (New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 238, 240, 226))), (New-Object System.Drawing.RectangleF 0, ([float](395 * $s)), $size, ([float](70 * $s))), $fmt)
        $g.DrawString("Proximity voice & radios, run by your server", $sub, (New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 255, 200, 110))), (New-Object System.Drawing.RectangleF 0, ([float](462 * $s)), $size, ([float](32 * $s))), $fmt)
    }
    $g.Dispose()
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

Draw-Art 512 (Join-Path $art "preview.png") $true
Draw-Art 256 (Join-Path $art "logo.png") $false
$radio.Dispose()
& "$ArmaTools\ImageToPAA\ImageToPAA.exe" (Join-Path $art "logo.png") (Join-Path $root "mod\logo_ca.paa") | Out-Null
Get-ChildItem (Join-Path $art "preview.png"), (Join-Path $art "logo.png"), (Join-Path $root "mod\logo_ca.paa") | Select-Object Name, Length
