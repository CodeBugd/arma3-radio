<#
  Draws the radio faces (at 2x: 1024x2048 / 2048x1024) for the Ctrl+P / Alt+P menu and writes the matching dialog config, so
  the clickable buttons always sit exactly on the drawn ones (one layout table, used for both).

    addon\arma3radio\ui\hh_ca.paa   handheld face, 512x1024 (portrait)
    addon\arma3radio\ui\lr_ca.paa   long-range face, 1024x512 (landscape)
    addon\arma3radio\radio_ui.hpp   dialogs DR_RadioHH / DR_RadioLR (GENERATED - edit this script)

  All artwork is original (drawn here). Run by tools\build_mod.ps1.
#>
param([string]$ArmaTools = "C:\Program Files (x86)\Steam\steamapps\common\Arma 3 Tools")
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent $PSScriptRoot
$addon = Join-Path $root "addon\arma3radio"
$uiDir = Join-Path $addon "ui"
$artDir = Join-Path $root "art"
New-Item -ItemType Directory -Force $uiDir, $artDir | Out-Null
$inv = [Globalization.CultureInfo]::InvariantCulture

# ---- Layout (pixels in the image). id = idc offset from the dialog's base. ----
# Button ids: 21 ch down, 22 ch up, 23 2nd down, 24 2nd up, 25 ear, 26 ear 2, 27 speaker,
#             28 swap, 29 vol down, 30 vol up.  The LCD text area is id 10.
$layouts = @{
    hh = @{
        size = @(512, 1024); title = "A3R  HANDHELD"
        lcd = @(126, 318, 260, 168); led = @(352, 252, 22, 22)
        buttons = @(
            @(21, "CH $([char]0x25BC)",  110, 540, 140, 68), @(22, "CH $([char]0x25B2)",  262, 540, 140, 68),
            @(23, "2ND $([char]0x25BC)", 110, 622, 140, 68), @(24, "2ND $([char]0x25B2)", 262, 622, 140, 68),
            @(29, "VOL $([char]0x2212)", 110, 704, 140, 68), @(30, "VOL +",               262, 704, 140, 68),
            @(25, "EAR",                 110, 786, 140, 68), @(26, "EAR 2",               262, 786, 140, 68),
            @(27, "SPK",                 110, 868, 140, 68), @(28, "SWAP",                262, 868, 140, 68)
        )
    }
    lr = @{
        size = @(1024, 512); title = "A3R  LONG-RANGE"
        lcd = @(352, 128, 320, 168); led = @(700, 84, 22, 22)
        buttons = @(
            @(21, "CH $([char]0x25BC)",  48, 128, 120, 64),  @(22, "CH $([char]0x25B2)",  180, 128, 120, 64),
            @(23, "2ND $([char]0x25BC)", 48, 204, 120, 64),  @(24, "2ND $([char]0x25B2)", 180, 204, 120, 64),
            @(29, "VOL $([char]0x2212)", 48, 280, 120, 64),  @(30, "VOL +",               180, 280, 120, 64),
            @(25, "EAR",                 724, 128, 120, 64), @(26, "EAR 2",               856, 128, 120, 64),
            @(27, "SPK",                 724, 204, 120, 64), @(28, "SWAP",                856, 204, 120, 64)
        )
    }
}

function Color($a, $r, $g, $b) { [System.Drawing.Color]::FromArgb($a, $r, $g, $b) }
function RoundRect([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddArc($x, $y, 2 * $r, 2 * $r, 180, 90)
    $p.AddArc($x + $w - 2 * $r, $y, 2 * $r, 2 * $r, 270, 90)
    $p.AddArc($x + $w - 2 * $r, $y + $h - 2 * $r, 2 * $r, 2 * $r, 0, 90)
    $p.AddArc($x, $y + $h - 2 * $r, 2 * $r, 2 * $r, 90, 90)
    $p.CloseFigure()
    $p
}

$script:Scale = 2   # drawn at twice the layout size: sharper text and edges in game

function Brush($a, $r, $gg, $b) { New-Object System.Drawing.SolidBrush (Color $a $r $gg $b) }
function VGrad([float]$y0, [float]$y1, $c0, $c1) {
    if ($y1 -le $y0) { $y1 = $y0 + 1 }
    New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.PointF 0, ($y0 - 0.5)), (New-Object System.Drawing.PointF 0, ($y1 + 0.5)), $c0, $c1
}
function UiFont([float]$px, [bool]$bold = $true) {
    $fams = (New-Object System.Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }
    $name = if ($bold -and ($fams -contains "Bahnschrift SemiBold")) { "Bahnschrift SemiBold" } elseif ($fams -contains "Bahnschrift") { "Bahnschrift" } else { "Segoe UI" }
    $style = if ($bold -and $name -eq "Segoe UI") { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    New-Object System.Drawing.Font $name, $px, $style, ([System.Drawing.GraphicsUnit]::Pixel)
}

# Edge light: a light rim fading out from the top and a dark rim fading in to the bottom (raised), or the
# other way round (recessed).
function Rim($path, [float]$top, [float]$bot, [float]$width, [int]$hiA, [int]$loA, [bool]$recessed = $false) {
    $light = Color $hiA 255 255 240; $shade = Color $loA 0 0 0; $none = Color 0 0 0 0
    $br = VGrad $top $bot $none $none
    $blend = New-Object System.Drawing.Drawing2D.ColorBlend 3
    $blend.Positions = [float[]]@(0, 0.5, 1)
    $blend.Colors = if ($recessed) { @($shade, $none, $light) } else { @($light, $none, $shade) }
    $br.InterpolationColors = $blend
    $script:g.DrawPath((New-Object System.Drawing.Pen $br, $width), $path)
}

function Screw([float]$cx, [float]$cy, [float]$r, [float]$angle) {
    $script:g.FillEllipse((Brush 160 0 0 0), $cx - $r + 0.8, $cy - $r + 1.2, 2 * $r, 2 * $r)
    $script:g.FillEllipse((VGrad ($cy - $r) ($cy + $r) (Color 255 150 152 140) (Color 255 70 72 64)), $cx - $r, $cy - $r, 2 * $r, 2 * $r)
    $rad = $angle * [Math]::PI / 180; $dx = [Math]::Cos($rad) * $r * 0.75; $dy = [Math]::Sin($rad) * $r * 0.75
    $script:g.DrawLine((New-Object System.Drawing.Pen (Color 255 30 32 28), ($r * 0.35)), [float]($cx - $dx), [float]($cy - $dy), [float]($cx + $dx), [float]($cy + $dy))
}

# Knurled knob: toothed skirt, smooth cap, white index line.
function Knob([float]$cx, [float]$cy, [float]$r, [int]$teeth, [float]$angle) {
    $pts = New-Object 'System.Collections.Generic.List[System.Drawing.PointF]'
    for ($i = 0; $i -lt $teeth * 2; $i++) {
        $a = [Math]::PI * $i / $teeth
        $rr = if ($i % 2 -eq 0) { $r } else { $r * 0.91 }
        $pts.Add((New-Object System.Drawing.PointF ([float]($cx + [Math]::Cos($a) * $rr)), ([float]($cy + [Math]::Sin($a) * $rr))))
    }
    $script:g.FillEllipse((Brush 150 0 0 0), $cx - $r + 2, $cy - $r + 4, 2 * $r, 2 * $r)
    $script:g.FillPolygon((VGrad ($cy - $r) ($cy + $r) (Color 255 58 60 54) (Color 255 18 19 17)), $pts.ToArray())
    $cr = $r * 0.74
    $cap = New-Object System.Drawing.Drawing2D.GraphicsPath
    $cap.AddEllipse($cx - $cr, $cy - $cr, 2 * $cr, 2 * $cr)
    $script:g.FillPath((VGrad ($cy - $cr) ($cy + $cr) (Color 255 78 81 72) (Color 255 34 36 31)), $cap)
    Rim $cap ($cy - $cr) ($cy + $cr) 1.5 70 120
    $rad = ($angle - 90) * [Math]::PI / 180
    $script:g.DrawLine((New-Object System.Drawing.Pen (Color 230 235 235 220), ($r * 0.09)), [float]($cx + [Math]::Cos($rad) * $cr * 0.25), [float]($cy + [Math]::Sin($rad) * $cr * 0.25), [float]($cx + [Math]::Cos($rad) * $cr * 0.92), [float]($cy + [Math]::Sin($rad) * $cr * 0.92))
}

# Scale marks around a knob.
function Ticks([float]$cx, [float]$cy, [float]$r0, [float]$r1, [int]$n) {
    $pen = New-Object System.Drawing.Pen (Color 170 225 228 210), 2
    for ($i = 0; $i -lt $n; $i++) {
        $a = (-225 + 270 * $i / ($n - 1)) * [Math]::PI / 180
        $len = if ($i % 2 -eq 0) { $r1 } else { $r0 + ($r1 - $r0) * 0.55 }
        $script:g.DrawLine($pen, [float]($cx + [Math]::Cos($a) * $r0), [float]($cy + [Math]::Sin($a) * $r0), [float]($cx + [Math]::Cos($a) * $len), [float]($cy + [Math]::Sin($a) * $len))
    }
}

# Rubber key with a printed legend.
function Key([float]$bx, [float]$by, [float]$bw, [float]$bh, [string]$label, $font) {
    $script:g.FillPath((Brush 170 0 0 0), (RoundRect ($bx + 1) ($by + 5) $bw $bh 14))
    $p = RoundRect $bx $by $bw $bh 14
    $script:g.FillPath((VGrad $by ($by + $bh) (Color 255 66 70 60) (Color 255 33 36 30)), $p)
    # soft dome: a lighter oval in the upper half
    $script:g.FillEllipse((VGrad $by ($by + $bh * 0.6) (Color 16 255 255 255) (Color 0 255 255 255)), $bx + $bw * 0.08, $by + 3, $bw * 0.84, $bh * 0.55)
    Rim $p $by ($by + $bh) 2 60 140
    $fmt = New-Object System.Drawing.StringFormat; $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
    $rect = New-Object System.Drawing.RectangleF $bx, ($by + 1), $bw, $bh
    $script:g.DrawString($label, $font, (Brush 120 0 0 0), (New-Object System.Drawing.RectangleF ($bx + 1), ($by + 2.5), $bw, $bh), $fmt)
    $script:g.DrawString($label, $font, (Brush 245 236 238 222), $rect, $fmt)
}

# Screen: deep bezel, backlit glass, faint glare (kept off the text area's contrast).
function Screen($box) {
    $bx = $box[0]; $by = $box[1]; $bw = $box[2]; $bh = $box[3]
    $bezel = RoundRect ($bx - 18) ($by - 18) ($bw + 36) ($bh + 36) 16
    $script:g.FillPath((VGrad ($by - 18) ($by + $bh + 18) (Color 255 26 28 24) (Color 255 14 15 13)), $bezel)
    Rim $bezel ($by - 18) ($by + $bh + 18) 2 50 160
    $glassPath = RoundRect $bx $by $bw $bh 8
    $script:g.FillPath((VGrad $by ($by + $bh) (Color 255 46 90 54) (Color 255 24 54 32)), $glassPath)
    $script:g.SetClip($glassPath)
    # pixel grid
    $grid = New-Object System.Drawing.Pen (Color 16 0 0 0), 0.6
    for ($x = $bx; $x -lt $bx + $bw; $x += 4) { $script:g.DrawLine($grid, [float]$x, [float]$by, [float]$x, [float]($by + $bh)) }
    for ($y = $by; $y -lt $by + $bh; $y += 4) { $script:g.DrawLine($grid, [float]$bx, [float]$y, [float]($bx + $bw), [float]$y) }
    # glare band
    $glare = @((New-Object System.Drawing.PointF ($bx + $bw * 0.55), $by), (New-Object System.Drawing.PointF ($bx + $bw * 0.8), $by),
               (New-Object System.Drawing.PointF ($bx + $bw * 0.45), ($by + $bh)), (New-Object System.Drawing.PointF ($bx + $bw * 0.2), ($by + $bh)))
    $script:g.FillPolygon((Brush 10 255 255 255), [System.Drawing.PointF[]]$glare)
    $script:g.FillRectangle((VGrad $by ($by + 10) (Color 70 0 0 0) (Color 0 0 0 0)), [float]$bx, [float]$by, [float]$bw, 10)
    $script:g.ResetClip()
    Rim $glassPath $by ($by + $bh) 1.5 40 120 $true
}

# Status light lens (the game colours the light itself on top: red sending, green receiving).
function LedLens($box) {
    $cx = $box[0] + $box[2] / 2; $cy = $box[1] + $box[3] / 2; $r = $box[2] / 2
    $script:g.FillEllipse((Brush 255 14 15 13), $cx - $r - 4, $cy - $r - 4, 2 * $r + 8, 2 * $r + 8)
    $script:g.FillEllipse((VGrad ($cy - $r) ($cy + $r) (Color 255 40 52 40) (Color 255 20 28 20)), $cx - $r, $cy - $r, 2 * $r, 2 * $r)
}

function Grain($path, [float]$x0, [float]$y0, [float]$x1, [float]$y1, [int]$count) {
    $rnd = New-Object System.Random 7
    $lite = Brush 14 255 255 255; $dk = Brush 22 0 0 0
    $script:g.SetClip($path)
    for ($i = 0; $i -lt $count; $i++) {
        $x = $x0 + $rnd.NextDouble() * ($x1 - $x0); $y = $y0 + $rnd.NextDouble() * ($y1 - $y0)
        $script:g.FillRectangle($(if ($i % 2) { $lite } else { $dk }), [float]$x, [float]$y, [float]0.8, [float]0.8)
    }
    $script:g.ResetClip()
}

function Etch([string]$text, $font, [float]$x, [float]$y, [int]$alpha = 215, [string]$align = "Near") {
    $fmt = New-Object System.Drawing.StringFormat; $fmt.Alignment = $align
    $script:g.DrawString($text, $font, (Brush 140 0 0 0), [float]($x + 1), [float]($y + 1.5), $fmt)
    $script:g.DrawString($text, $font, (Brush $alpha 226 230 208), [float]$x, [float]$y, $fmt)
}

function Draw-Face($key) {
    $L = $layouts[$key]
    $W = $L.size[0]; $H = $L.size[1]
    $bmp = New-Object System.Drawing.Bitmap ($W * $script:Scale), ($H * $script:Scale), ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $script:g = [System.Drawing.Graphics]::FromImage($bmp)
    $script:g.SmoothingMode = 'AntiAlias'; $script:g.TextRenderingHint = 'AntiAliasGridFit'; $script:g.PixelOffsetMode = 'HighQuality'
    $script:g.Clear([System.Drawing.Color]::Transparent)
    $script:g.ScaleTransform($script:Scale, $script:Scale)
    $gg = $script:g
    $keyFont = UiFont $(if ($key -eq "hh") { 23 } else { 20 })
    $titleFont = UiFont 21
    $smallFont = UiFont 13
    $tinyFont = UiFont 11 $false

    if ($key -eq "hh") {
        # ---- Handheld: antenna, knob, grips, push-to-talk bar ----
        # antenna: collar + ribbed rubber whip with a rounded cap
        $gg.FillPath((VGrad 192 230 (Color 255 70 72 66) (Color 255 26 27 24)), (RoundRect 312 192 54 38 8))
        $ant = RoundRect 322 26 34 176 17
        $gg.FillPath((Brush 140 0 0 0), (RoundRect 325 30 34 176 17))
        $antBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.PointF 321, 0), (New-Object System.Drawing.PointF 357, 0), (Color 255 52 55 48), (Color 255 16 17 15)
        $gg.FillPath($antBrush, $ant)
        $rib = New-Object System.Drawing.Pen (Color 90 0 0 0), 2
        $ribHi = New-Object System.Drawing.Pen (Color 40 255 255 255), 1
        for ($y = 70; $y -lt 196; $y += 11) { $gg.DrawLine($rib, [float]324, [float]$y, [float]354, [float]$y); $gg.DrawLine($ribHi, [float]324, [float]($y + 2), [float]354, [float]($y + 2)) }
        $gg.FillEllipse((VGrad 22 46 (Color 255 66 68 60) (Color 255 26 27 24)), 320, 22, 38, 26)
        # channel knob on top
        $gg.FillPath((VGrad 196 226 (Color 255 60 62 56) (Color 255 24 25 22)), (RoundRect 168 196 44 30 6))
        Knob 190 186 38 22 35
        $body = RoundRect 70 214 372 790 46
        $grad = VGrad 214 1004 (Color 255 92 102 72) (Color 255 54 62 42)
        # side grips and the push-to-talk bar (left side)
        foreach ($gx in 60, 432) { $gg.FillPath((VGrad 300 920 (Color 255 40 43 36) (Color 255 22 24 20)), (RoundRect $gx 300 20 620 10)) }
        $gg.FillPath((Brush 160 0 0 0), (RoundRect 48 384 24 170 10))
        $ptt = RoundRect 46 380 24 170 10
        $gg.FillPath((New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.PointF 46, 0), (New-Object System.Drawing.PointF 70, 0), (Color 255 70 74 64), (Color 255 24 26 22)), $ptt)
        for ($y = 396; $y -lt 540; $y += 9) { $gg.DrawLine((New-Object System.Drawing.Pen (Color 80 0 0 0), 1.5), [float]50, [float]$y, [float]66, [float]$y) }
    } else {
        # ---- Long range: carry handle on two blocks ----
        foreach ($hx in 186, 790) {
            $gg.FillPath((Brush 150 0 0 0), (RoundRect ($hx + 2) 34 48 40 8))
            $gg.FillPath((VGrad 30 70 (Color 255 64 66 58) (Color 255 24 25 22)), (RoundRect $hx 30 48 40 8))
            Screw ($hx + 24) 46 6 30
        }
        $gg.FillPath((Brush 150 0 0 0), (RoundRect 212 20 600 26 13))
        $bar = RoundRect 210 16 604 26 13
        $gg.FillPath((VGrad 16 42 (Color 255 84 86 78) (Color 255 20 21 19)), $bar)
        Rim $bar 16 42 1.5 90 120
        $body = RoundRect 16 60 992 440 40
        $grad = VGrad 60 500 (Color 255 84 94 66) (Color 255 48 55 38)
    }

    # ---- Body: shadow, painted polymer with grain, edge light ----
    $gg.TranslateTransform(3, 7); $gg.FillPath((Brush 120 0 0 0), $body); $gg.TranslateTransform(-3, -7)
    $gg.FillPath($grad, $body)
    $bb = $body.GetBounds()
    Grain $body $bb.X $bb.Y ($bb.X + $bb.Width) ($bb.Y + $bb.Height) $(if ($key -eq "hh") { 26000 } else { 34000 })
    Rim $body $bb.Y ($bb.Y + $bb.Height) 4 70 200
    $gg.DrawPath((New-Object System.Drawing.Pen (Color 255 16 18 14), 2.5), $body)

    # ---- Recessed front panel and its screws ----
    if ($key -eq "hh") { $panel = RoundRect 92 236 328 746 30; $screws = @(@(110, 254), @(402, 254), @(110, 964), @(402, 964)) }
    else { $panel = RoundRect 32 76 960 408 28; $screws = @(@(48, 92), @(976, 92), @(48, 468), @(976, 468)) }
    $pb = $panel.GetBounds()
    $gg.FillPath((Brush 34 0 0 0), $panel)
    Rim $panel $pb.Y ($pb.Y + $pb.Height) 2.5 60 150 $true
    $ang = 20
    foreach ($s in $screws) { Screw $s[0] $s[1] 7 $ang; $ang += 47 }

    # ---- Labels ----
    if ($key -eq "hh") {
        Etch "A3R" $titleFont 124 250 230
        Etch "HANDHELD" $smallFont 172 256 190
    } else {
        Etch "A3R" $titleFont 66 84 230
        Etch "LONG-RANGE" $smallFont 114 90 190
        Etch "LRR-20   HF/VHF" $smallFont 948 90 170 "Far"
    }

    Screen $L.lcd
    LedLens $L.led
    foreach ($b in $L.buttons) {
        # Not $w/$h: PowerShell names ignore case, so they'd overwrite the image size $W/$H.
        $id, $label, $bx, $by, $bw, $bh = $b
        Key $bx $by $bw $bh $label $keyFont
    }

    if ($key -eq "hh") {
        # speaker slots under the keys
        for ($r = 0; $r -lt 3; $r++) {
            for ($c = 0; $c -lt 6; $c++) {
                $sx = 128 + $c * 44; $sy = 946 + $r * 13
                $gg.FillPath((Brush 255 14 15 13), (RoundRect $sx $sy 34 7 3.5))
                $gg.DrawLine((New-Object System.Drawing.Pen (Color 40 255 255 255), 1), [float]($sx + 3), [float]($sy + 7.5), [float]($sx + 31), [float]($sy + 7.5))
            }
        }
    } else {
        # knobs with scales
        foreach ($k in @(@(470, 392, 210), @(612, 392, 120))) {
            Ticks $k[0] $k[1] 58 68 11
            Knob $k[0] $k[1] 50 26 $k[2]
        }
        # audio connector (6 pins) and antenna connector
        $gg.FillEllipse((Brush 150 0 0 0), 763, 333, 70, 70)
        $gg.FillEllipse((VGrad 330 400 (Color 255 120 116 92) (Color 255 60 58 44)), 760, 330, 70, 70)
        $gg.FillEllipse((Brush 255 18 19 16), 772, 342, 46, 46)
        for ($i = 0; $i -lt 6; $i++) { $a = [Math]::PI * 2 * $i / 6; $gg.FillEllipse((Brush 255 190 165 90), [float](795 + [Math]::Cos($a) * 12 - 3), [float](365 + [Math]::Sin($a) * 12 - 3), 6, 6) }
        $gg.FillEllipse((Brush 150 0 0 0), 873, 337, 60, 60)
        $gg.FillEllipse((VGrad 334 394 (Color 255 175 172 160) (Color 255 85 84 78)), 870, 334, 60, 60)
        $gg.FillEllipse((Brush 255 22 23 20), 884, 348, 32, 32)
        $gg.FillEllipse((Brush 255 205 175 95), 896, 360, 8, 8)
        Etch "AUDIO" $tinyFont 795 408 170 "Center"
        Etch "ANT" $tinyFont 900 408 170 "Center"
        # cooling fins
        for ($c = 0; $c -lt 10; $c++) {
            $fx = 54 + $c * 25
            $gg.FillPath((Brush 140 0 0 0), (RoundRect ($fx + 2) 374 14 82 6))
            $gg.FillPath((New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.PointF $fx, 0), (New-Object System.Drawing.PointF ($fx + 14), 0), (Color 255 66 70 58), (Color 255 22 24 20)), (RoundRect $fx 370 14 82 6))
        }
    }

    $gg.Dispose()
    $png = Join-Path $artDir "radio_$key.png"
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    & "$ArmaTools\ImageToPAA\ImageToPAA.exe" $png (Join-Path $uiDir "${key}_ca.paa") | Out-Null
    if (-not (Test-Path (Join-Path $uiDir "${key}_ca.paa"))) { throw "ImageToPAA failed for $png" }
}

function F([double]$v) { $v.ToString("0.#####", $inv) }

# ---- Config: one dialog per radio. Positions are fractions of the drawn image. ----
function Write-Dialog($key, $idd, $P) {
    $L = $layouts[$key]
    $W = $L.size[0]; $H = $L.size[1]
    # Parameter names must differ from $W/$H: PowerShell variable names ignore case.
    $pos = { param($px, $py, $pw, $ph)
        "x = QUOTE(${P}_X + ${P}_W * $(F ($px / $W))); y = QUOTE(${P}_Y + ${P}_H * $(F ($py / $H))); w = QUOTE(${P}_W * $(F ($pw / $W))); h = QUOTE(${P}_H * $(F ($ph / $H)));"
    }
    $base = $idd * 100
    $lines = @()
    $lines += "class DR_Radio$($key.ToUpper()) {"
    $lines += "    idd = $idd;"
    $lines += "    movingEnable = 0;"
    $lines += "    enableSimulation = 1;"
    $lines += "    onLoad = ""['load', _this select 0, '$key'] call DR_fnc_radioMenu"";"
    $lines += "    onUnload = ""DR_menuRadio = ''"";"
    $lines += "    class ControlsBackground {"
    $lines += "        class Face: RscPicture { text = ""\arma3radio\ui\${key}_ca.paa""; $(& $pos 0 0 $W $H) };"
    $lines += "    };"
    $lines += "    class Controls {"
    $box = $L.lcd
    $lines += "        class Lcd: DR_RadioLcd { idc = $($base + 10); $(& $pos ($box[0] + 6) ($box[1] + 4) ($box[2] - 12) ($box[3] - 8)) };"
    $led = $L.led
    $lines += "        class Led: RscPicture { idc = $($base + 11); text = ""\A3\ui_f\data\map\markers\military\dot_CA.paa""; colorText[] = {0.2, 0.3, 0.2, 1}; $(& $pos ($led[0] - 6) ($led[1] - 6) ($led[2] + 12) ($led[3] + 12)) };"
    foreach ($b in $L.buttons) {
        $id, $label, $bx, $by, $bw, $bh = $b
        $tip = $label.Replace([string][char]0x25BC, "down").Replace([string][char]0x25B2, "up").Replace([string][char]0x2212, "-")
        $lines += "        class Btn${id}: DR_RadioKey { idc = $($base + $id); tooltip = ""$tip""; $(& $pos $bx $by $bw $bh) };"
    }
    # Tab row above the radio: a fixed width (TAB_U = one screen height, in width units) centred
    # on the radio, so the tabs fit even over the narrow handheld. Voice strip below it.
    # Tab row above the radio and voice strip below it: fixed sizes (TAB_U = one screen height, in width
    # units) centred on the radio, the same on both radios. Each key = a pill picture (idc +20 for the
    # tabs, +20 for the voice keys) with a see-through text button on top; fn_radioMenu swaps the picture
    # for the selected tab / voice level.
    $cx = "${P}_X + ${P}_W * 0.5"
    $pill = { param($cls, $idc, $picIdc, $tex, $label, $handler, $x0, $wid, $yExpr)
        $where = "x = QUOTE($cx + TAB_U * $x0); y = QUOTE($yExpr); w = QUOTE(TAB_U * $wid); h = QUOTE(safezoneH * 0.04);"
        "        class ${cls}Bg: RscPicture { $picIdc text = ""\arma3radio\ui\pill_${tex}_ca.paa""; $where };"
        "        class ${cls}: DR_PillKey { $idc text = ""$label""; $handler $where };"
    }
    $top = "${P}_Y - safezoneH * 0.055"
    $lines += & $pill "TabHH" "idc = $($base + 41);" "idc = $($base + 61);" "tab" "HANDHELD" "onButtonClick = ""['tab', 'hh'] call DR_fnc_radioMenu"";" "-0.27" "0.17" $top
    $lines += & $pill "TabLR" "idc = $($base + 42);" "idc = $($base + 62);" "tab" "LONG-RANGE" "onButtonClick = ""['tab', 'mp'] call DR_fnc_radioMenu"";" "-0.09" "0.17" $top
    $lines += & $pill "Check" "idc = $($base + 44);" "" "check" "CHECK" "tooltip = ""Radio check: hear your last words the way the radio sounds (only you hear it)""; onButtonClick = ""['radioCheck'] call DR_fnc_radioMenu"";" "0.09" "0.11" $top
    $lines += & $pill "Close" "" "" "close" "X" "action = ""closeDialog 0"";" "0.21" "0.07" $top
    $bottom = "${P}_Y + ${P}_H + safezoneH * 0.012"
    $lines += & $pill "VoiceText" "idc = $($base + 50);" "" "label" "VOICE" "" "-0.245" "0.1" $bottom
    foreach ($v in @(@(51, "WHISPER", -0.135), @(52, "NORMAL", -0.005), @(53, "YELL", 0.125))) {
        $lines += & $pill "Voice$($v[0])" "idc = $($base + $v[0]);" "idc = $($base + $v[0] + 20);" "voice" $v[1] "onButtonClick = ""['voiceSet', $($v[0] - 51)] call DR_fnc_radioMenu"";" (F $v[2]) "0.12" $bottom
    }
    $lines += "    };"
    $lines += "};"
    $lines
}

Draw-Face "hh"
Draw-Face "lr"

# Pill keys for the tab row and voice strip (same rubber look as the radio keys). Each texture is 512x128
# (Arma wants power-of-two sizes) but stretched onto a control of a known shape, so it is drawn squeezed
# sideways by the same amount: corners come out round in game. $on = the selected tab / voice level.
function Draw-Pill([string]$name, [double]$aspect, [bool]$on, [bool]$plate = $false) {
    $bmp = New-Object System.Drawing.Bitmap 512, 128, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $script:g = [System.Drawing.Graphics]::FromImage($bmp)
    $script:g.SmoothingMode = 'AntiAlias'; $script:g.PixelOffsetMode = 'HighQuality'
    $script:g.Clear([System.Drawing.Color]::Transparent)
    $vw = 128 * $aspect   # virtual width at the control's real shape
    $script:g.ScaleTransform([float](512 / $vw), 1)
    $px = 6; $py = 8; $pw = $vw - 12; $ph = 104; $pr = 30
    $script:g.FillPath((Brush 150 0 0 0), (RoundRect ($px + 2) ($py + 9) $pw $ph $pr))
    $pill = RoundRect $px $py $pw $ph $pr
    if ($plate) {
        $body = VGrad $py ($py + $ph) (Color 245 30 34 27) (Color 245 18 20 16)
    } elseif ($on) {
        $body = VGrad $py ($py + $ph) (Color 255 104 116 80) (Color 255 60 68 44)
    } else {
        $body = VGrad $py ($py + $ph) (Color 255 72 80 58) (Color 255 36 40 30)
    }
    $script:g.FillPath($body, $pill)
    if (-not $plate) {
        $script:g.FillEllipse((VGrad $py ($py + $ph * 0.6) (Color 24 255 255 255) (Color 0 255 255 255)), $px + $pw * 0.06, $py + 5, $pw * 0.88, $ph * 0.5)
    }
    Rim $pill $py ($py + $ph) 4 $(if ($plate) { 30 } else { 80 }) 170 $plate
    if ($on) {
        # amber "selected" strip along the bottom
        $script:g.FillPath((Brush 255 255 186 70), (RoundRect ($px + $pw * 0.22) ($py + $ph - 20) ($pw * 0.56) 9 4.5))
        $script:g.FillPath((Brush 60 255 200 90), (RoundRect ($px + $pw * 0.2) ($py + $ph - 24) ($pw * 0.6) 17 8))
    }
    $script:g.Dispose()
    $png = Join-Path $artDir "pill_$name.png"
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    & "$ArmaTools\ImageToPAA\ImageToPAA.exe" $png (Join-Path $uiDir "pill_${name}_ca.paa") | Out-Null
    if (-not (Test-Path (Join-Path $uiDir "pill_${name}_ca.paa"))) { throw "ImageToPAA failed for $png" }
}
# Shapes = control width / height in the menu (see Write-Dialog: tabs 0.17, close 0.07, voice 0.12, label 0.10, all x 0.04).
Draw-Pill "tab" 4.25 $false
Draw-Pill "tab_on" 4.25 $true
Draw-Pill "close" 1.75 $false
Draw-Pill "check" 2.75 $false
Draw-Pill "voice" 3 $false
Draw-Pill "voice_on" 3 $true
Draw-Pill "label" 2.5 $false $true

# ---- On-screen badge (hud.hpp / fn_hud): header plate, one strip per talker, signal bars ----
function New-Canvas([double]$aspect) {
    $bmp = New-Object System.Drawing.Bitmap 512, 128, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $script:g = [System.Drawing.Graphics]::FromImage($bmp)
    $script:g.SmoothingMode = 'AntiAlias'; $script:g.PixelOffsetMode = 'HighQuality'
    $script:g.Clear([System.Drawing.Color]::Transparent)
    $script:g.ScaleTransform([float](512 / (128 * $aspect)), 1)
    $bmp
}
function Save-Canvas($bmp, [string]$name) {
    $script:g.Dispose()
    $png = Join-Path $artDir "$name.png"
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    & "$ArmaTools\ImageToPAA\ImageToPAA.exe" $png (Join-Path $uiDir "${name}_ca.paa") | Out-Null
    if (-not (Test-Path (Join-Path $uiDir "${name}_ca.paa"))) { throw "ImageToPAA failed for $png" }
}

# Header plate: olive radio body with a recessed dark display, a lens for the status light and two screws.
# Shape 0.30 x 0.055 (TAB_U x safezoneH) = 5.45 : 1.
$hw = 128 * 5.4545
$bmp = New-Canvas 5.4545
$plate = RoundRect 4 6 ($hw - 8) 112 26
$script:g.FillPath((Brush 140 0 0 0), (RoundRect 6 12 ($hw - 8) 112 26))
$script:g.FillPath((VGrad 6 118 (Color 240 92 102 72) (Color 240 50 58 40)), $plate)
Grain $plate 4 6 ($hw - 4) 118 9000
Rim $plate 6 118 4 80 190
$disp = RoundRect 104 24 ($hw - 140) 76 14
$script:g.FillPath((VGrad 24 100 (Color 255 34 66 40) (Color 255 18 40 24)), $disp)
Rim $disp 24 100 3 40 150 $true
$script:g.FillEllipse((Brush 255 14 15 13), 26, 30, 64, 64)
$script:g.FillEllipse((VGrad 38 82 (Color 255 40 52 40) (Color 255 20 28 20)), 34, 38, 48, 48)
Screw ($hw - 22) 34 7 30
Screw ($hw - 22) 92 7 120
Save-Canvas $bmp "hud_head"

# Talker strip: a dark display line. Shape 0.30 x 0.034 = 8.82 : 1.
$rw = 128 * 8.8235
$bmp = New-Canvas 8.8235
$strip = RoundRect 4 8 ($rw - 8) 108 22
$script:g.FillPath((Brush 120 0 0 0), (RoundRect 6 14 ($rw - 8) 108 22))
$script:g.FillPath((VGrad 8 116 (Color 228 30 58 36) (Color 228 14 32 19)), $strip)
Rim $strip 8 116 3 50 170 $true
$script:g.DrawPath((New-Object System.Drawing.Pen (Color 200 70 80 56), 3), $strip)
Save-Canvas $bmp "hud_row"

# Signal bars 0..5 (white; the game tints them green / amber / red). 128x64, shape 2 : 1.
for ($n = 0; $n -le 5; $n++) {
    $bmp = New-Object System.Drawing.Bitmap 128, 64, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $script:g = [System.Drawing.Graphics]::FromImage($bmp)
    $script:g.SmoothingMode = 'AntiAlias'
    $script:g.Clear([System.Drawing.Color]::Transparent)
    for ($i = 0; $i -lt 5; $i++) {
        $bh = 12 + $i * 11; $bx = 8 + $i * 23
        $alpha = if ($i -lt $n) { 255 } else { 70 }
        $script:g.FillPath((Brush $alpha 255 255 255), (RoundRect $bx (60 - $bh) 16 $bh 3))
    }
    Save-Canvas $bmp "sig_$n"
}

# Direction finder (hud.hpp DR_Df / fn_df): a ring with ticks and a needle, both white (tinted in game).
# 256x256 each. Everything in the needle stays within 100 px of the centre, so turning it (ctrlSetAngle
# about the middle) never pokes outside the ring; it points straight up at angle 0.
$bmp = New-Object System.Drawing.Bitmap 256, 256, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$script:g = [System.Drawing.Graphics]::FromImage($bmp)
$script:g.SmoothingMode = 'AntiAlias'
$script:g.Clear([System.Drawing.Color]::Transparent)
$script:g.DrawEllipse((New-Object System.Drawing.Pen (Color 255 255 255 255), 9), 12, 12, 232, 232)
for ($t = 0; $t -lt 12; $t++) {
    $a = $t * 30 * [math]::PI / 180
    $r0 = if ($t % 3 -eq 0) { 98 } else { 104 }
    $pen = New-Object System.Drawing.Pen (Color 255 255 255 255), ([float]$(if ($t % 3 -eq 0) { 6 } else { 4 }))
    $script:g.DrawLine($pen, [float](128 + $r0 * [math]::Sin($a)), [float](128 - $r0 * [math]::Cos($a)),
        [float](128 + 112 * [math]::Sin($a)), [float](128 - 112 * [math]::Cos($a)))
}
Save-Canvas $bmp "df_ring"

$bmp = New-Object System.Drawing.Bitmap 256, 256, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$script:g = [System.Drawing.Graphics]::FromImage($bmp)
$script:g.SmoothingMode = 'AntiAlias'
$script:g.Clear([System.Drawing.Color]::Transparent)
$head = New-Object System.Drawing.Drawing2D.GraphicsPath
$head.AddPolygon([System.Drawing.PointF[]]@(
    (New-Object System.Drawing.PointF 128, 30), (New-Object System.Drawing.PointF 150, 78),
    (New-Object System.Drawing.PointF 135, 74), (New-Object System.Drawing.PointF 135, 128),
    (New-Object System.Drawing.PointF 121, 128), (New-Object System.Drawing.PointF 121, 74),
    (New-Object System.Drawing.PointF 106, 78)))
$script:g.FillPath((Brush 255 255 255 255), $head)
$script:g.FillPath((Brush 150 255 255 255), (RoundRect 123 128 10 74 4))   # tail, dimmer
$script:g.FillEllipse((Brush 255 255 255 255), 116, 116, 24, 24)
$script:g.FillEllipse((Brush 255 40 60 40), 123, 123, 10, 10)
Save-Canvas $bmp "df_needle"

# Inventory / arsenal icons (256x256, drawn, original): handheld radio, manpack radio, direction finder.
function New-Icon {
    $bmp = New-Object System.Drawing.Bitmap 256, 256, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $script:g = [System.Drawing.Graphics]::FromImage($bmp)
    $script:g.SmoothingMode = 'AntiAlias'
    $script:g.Clear([System.Drawing.Color]::Transparent)
    $bmp
}
function Lcd([float]$x, [float]$y, [float]$w, [float]$h) {
    $p = RoundRect $x $y $w $h 6
    $script:g.FillPath((VGrad $y ($y + $h) (Color 255 120 170 110) (Color 255 60 100 58)), $p)
    $script:g.DrawPath((New-Object System.Drawing.Pen (Color 255 20 26 18), 3), $p)
}
$body = { param($a) VGrad 0 256 (Color 255 98 106 78) (Color 255 46 52 36) }

# Handheld: tall body, antenna, screen, keypad.
$bmp = New-Icon
$script:g.FillPath((Brush 255 28 30 24), (RoundRect 150 8 22 70 8))           # antenna
$script:g.FillPath((Brush 255 40 44 34), (RoundRect 172 30 16 18 4))          # knob
$b = RoundRect 76 56 110 192 20
$script:g.FillPath((& $body), $b)
$script:g.DrawPath((New-Object System.Drawing.Pen (Color 255 22 24 18), 5), $b)
Lcd 92 78 78 46
for ($r = 0; $r -lt 3; $r++) { for ($c = 0; $c -lt 3; $c++) {
    $script:g.FillPath((Brush 255 30 33 26), (RoundRect (94 + $c * 26) (140 + $r * 28) 20 20 5)) } }
$script:g.FillPath((Brush 255 30 33 26), (RoundRect 60 100 16 56 5))          # PTT bar
Save-Canvas $bmp "icon_handheld"

# Manpack: wide box with straps, whip antenna, connectors and a small screen.
$bmp = New-Icon
$pen = New-Object System.Drawing.Pen (Color 255 26 28 22), 7
$script:g.DrawLine($pen, 196, 70, 236, 6)                                     # whip antenna
$b = RoundRect 34 70 188 166 22
$script:g.FillPath((& $body), $b)
$script:g.DrawPath((New-Object System.Drawing.Pen (Color 255 22 24 18), 5), $b)
$script:g.FillPath((Brush 255 36 40 30), (RoundRect 56 70 22 166 6))         # straps
$script:g.FillPath((Brush 255 36 40 30), (RoundRect 178 70 22 166 6))
Lcd 92 96 72 40
$script:g.FillEllipse((Brush 255 28 30 24), 98, 156, 26, 26)                  # knobs
$script:g.FillEllipse((Brush 255 28 30 24), 134, 156, 26, 26)
$script:g.FillPath((Brush 255 28 30 24), (RoundRect 184 56 26 20 5))          # antenna base
Save-Canvas $bmp "icon_manpack"

# Direction finder: handheld box with a loop antenna and a needle dial.
$bmp = New-Icon
$script:g.DrawEllipse((New-Object System.Drawing.Pen (Color 255 26 28 22), 10), 78, 8, 100, 80)   # loop antenna
$script:g.FillPath((Brush 255 30 33 26), (RoundRect 120 80 16 30 4))
$b = RoundRect 52 104 152 142 22
$script:g.FillPath((& $body), $b)
$script:g.DrawPath((New-Object System.Drawing.Pen (Color 255 22 24 18), 5), $b)
$script:g.FillEllipse((VGrad 120 220 (Color 255 120 170 110) (Color 255 60 100 58)), 78, 118, 100, 100)
$script:g.DrawEllipse((New-Object System.Drawing.Pen (Color 255 20 26 18), 4), 78, 118, 100, 100)
$script:g.DrawLine((New-Object System.Drawing.Pen (Color 255 20 30 20), 7), 128, 168, 160, 134)   # needle
$script:g.FillEllipse((Brush 255 20 30 20), 120, 160, 16, 16)
Save-Canvas $bmp "icon_df"

$hpp = @(
    "// GENERATED by tools\make_radio_ui.ps1 - edit that script, not this file.",
    "// Radio menu: Ctrl+P handheld (DR_RadioHH), Alt+P long range (DR_RadioLR). Logic: fn_radioMenu.sqf.",
    "// Each dialog draws a radio face picture; the keys are see-through buttons placed exactly on the",
    "// drawn keys, and the LCD is structured text on the drawn screen. idc = idd * 100 + id.",
    "#define QUOTE(s) #s",
    "// Image size in screen units, keeping its shape on any aspect ratio (pixelW / pixelH).",
    "#define HH_H (safezoneH * 0.72)",
    "#define HH_W (HH_H * 0.5 * pixelW / pixelH)",
    "#define HH_X (safezoneX + safezoneW * 0.5 - HH_W * 0.5)",
    "#define HH_Y (safezoneY + safezoneH * 0.13)",
    "#define LR_H (safezoneH * 0.42)",
    "#define LR_W (LR_H * 2 * pixelW / pixelH)",
    "#define LR_X (safezoneX + safezoneW * 0.5 - LR_W * 0.5)",
    "#define LR_Y (safezoneY + safezoneH * 0.25)",
    "#define TAB_U (safezoneH * pixelW / pixelH)",
    "",
    "class RscText;",
    "class RscButton;",
    "class RscPicture;",
    "class RscStructuredText;",
    "",
    "class DR_Text: RscText { sizeEx = ""safezoneH * 0.024""; colorText[] = {0.9, 0.9, 0.9, 1}; colorBackground[] = {0.05, 0.06, 0.05, 0.8}; style = 2; };",
    "class DR_Button: RscButton {",
    "    sizeEx = ""safezoneH * 0.022"";",
    "    colorBackground[] = {0.12, 0.14, 0.11, 0.92};",
    "    colorBackgroundActive[] = {0.3, 0.42, 0.26, 1};",
    "    colorFocused[] = {0.12, 0.14, 0.11, 0.92};",
    "    colorDisabled[] = {0.5, 0.5, 0.5, 0.6};",
    "    colorBackgroundDisabled[] = {0.08, 0.08, 0.08, 0.9};",
    "};",
    "// See-through key: the drawn key shows through; a light glow on hover, darker when the radio is off.",
    "class DR_RadioKey: RscButton {",
    "    text = """";",
    "    onButtonClick = ""['click', _this select 0] call DR_fnc_radioMenu"";",
    "    colorBackground[] = {0, 0, 0, 0};",
    "    colorBackgroundActive[] = {0.75, 1, 0.7, 0.16};",
    "    colorFocused[] = {0, 0, 0, 0};",
    "    colorShadow[] = {0, 0, 0, 0};",
    "    colorBorder[] = {0, 0, 0, 0};",
    "    colorDisabled[] = {0, 0, 0, 0};",
    "    colorBackgroundDisabled[] = {0, 0, 0, 0.45};",
    "    offsetPressedX = 0; offsetPressedY = 0; offsetX = 0; offsetY = 0;",
    "};",
    "// Text button over a drawn pill (tab row / voice strip): the pill picture underneath shows through.",
    "class DR_PillKey: RscButton {",
    "    font = ""PuristaSemibold"";",
    "    sizeEx = ""safezoneH * 0.021"";",
    "    colorText[] = {0.93, 0.94, 0.87, 1};",
    "    colorBackground[] = {0, 0, 0, 0};",
    "    colorBackgroundActive[] = {1, 1, 0.9, 0.05};",
    "    colorFocused[] = {0, 0, 0, 0};",
    "    colorShadow[] = {0, 0, 0, 0};",
    "    colorBorder[] = {0, 0, 0, 0};",
    "    colorDisabled[] = {0.78, 0.8, 0.7, 1};",
    "    colorBackgroundDisabled[] = {0, 0, 0, 0};",
    "    offsetPressedX = 0; offsetPressedY = 0.002; offsetX = 0; offsetY = 0;",
    "    shadow = 2;",
    "};",
    "class DR_RadioLcd: RscStructuredText {",
    "    colorBackground[] = {0, 0, 0, 0};",
    "    size = ""safezoneH * 0.021"";",
    "    class Attributes { font = ""EtelkaMonospacePro""; color = ""#d4ffcc""; align = ""left""; shadow = 0; };",
    "};",
    ""
) + (Write-Dialog "hh" 745 "HH") + @("") + (Write-Dialog "lr" 746 "LR")
[IO.File]::WriteAllLines((Join-Path $addon "radio_ui.hpp"), $hpp, (New-Object Text.UTF8Encoding $false))
Write-Host "Radio UI: ui\hh_ca.paa, ui\lr_ca.paa, radio_ui.hpp"
