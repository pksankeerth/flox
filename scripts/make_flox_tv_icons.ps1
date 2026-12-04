Add-Type -AssemblyName System.Drawing

$resRoot = "D:\flox\android\app\src\main\res"
$manifestPath = "D:\flox\android\app\src\main\AndroidManifest.xml"

function New-FloxIcon([int]$size, [string]$outPath) {
New-Item -ItemType Directory -Force -Path (Split-Path $outPath) | Out-Null
$bmp = New-Object System.Drawing.Bitmap $size, $size
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

$rect = New-Object System.Drawing.Rectangle 0, 0, $size, $size
$bgBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
$rect,
[System.Drawing.Color]::FromArgb(255, 11, 17, 32),
[System.Drawing.Color]::FromArgb(255, 22, 32, 50),
45
)
$g.FillRectangle($bgBrush, $rect)

$pad = [int]($size * 0.14)
$triRect = New-Object System.Drawing.RectangleF $pad, $pad, ($size - 2 * $pad), ($size - 2 * $pad)
$triBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
$triRect,
[System.Drawing.Color]::FromArgb(255, 56, 189, 248),
[System.Drawing.Color]::FromArgb(255, 244, 63, 94),
35
)
$cx = $size / 2.0
$cy = $size / 2.0
$r = $size * 0.28
$pts = [System.Drawing.PointF[]]@(
(New-Object System.Drawing.PointF ($cx - $r * 0.55), ($cy - $r)),
(New-Object System.Drawing.PointF ($cx - $r * 0.55), ($cy + $r)),
(New-Object System.Drawing.PointF ($cx + $r * 0.95), $cy)
)
$g.FillPolygon($triBrush, $pts)

$bmp.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
}

function New-FloxBanner([int]$w, [int]$h, [string]$outPath) {
New-Item -ItemType Directory -Force -Path (Split-Path $outPath) | Out-Null
$bmp = New-Object System.Drawing.Bitmap $w, $h
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit

$rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
$bgBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
$rect,
[System.Drawing.Color]::FromArgb(255, 11, 17, 32),
[System.Drawing.Color]::FromArgb(255, 22, 32, 50),
20
)
$g.FillRectangle($bgBrush, $rect)

$accentPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(140, 56, 189, 248), 3)
$g.DrawRectangle($accentPen, 4, 4, ($w - 8), ($h - 8))

$iconSize = [int]($h * 0.44)
$ix = [int]($w * 0.20)
$iy = [int](($h - $iconSize) / 2)
$triRect = New-Object System.Drawing.RectangleF $ix, $iy, $iconSize, $iconSize
$triBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
$triRect,
[System.Drawing.Color]::FromArgb(255, 56, 189, 248),
[System.Drawing.Color]::FromArgb(255, 244, 63, 94),
35
)
$pts = [System.Drawing.PointF[]]@(
(New-Object System.Drawing.PointF ($ix + $iconSize * 0.22), ($iy + $iconSize * 0.16)),
(New-Object System.Drawing.PointF ($ix + $iconSize * 0.22), ($iy + $iconSize * 0.84)),
(New-Object System.Drawing.PointF ($ix + $iconSize * 0.88), ($iy + $iconSize * 0.50))
)
$g.FillPolygon($triBrush, $pts)

$fontSize = [float]($h * 0.24)
$font = New-Object System.Drawing.Font("Segoe UI", $fontSize, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
$textBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
$sf = New-Object System.Drawing.StringFormat
$sf.LineAlignment = [System.Drawing.StringAlignment]::Center
$textRect = New-Object System.Drawing.RectangleF ($ix + $iconSize + ($w * 0.04)), 0, ($w * 0.55), $h
$g.DrawString("FLOX", $font, $textBrush, $textRect, $sf)

$bmp.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
}

$sizes = @{
"mipmap-mdpi"    = 48
"mipmap-hdpi"    = 72
"mipmap-xhdpi"   = 96
"mipmap-xxhdpi"  = 144
"mipmap-xxxhdpi" = 192
}
foreach ($entry in $sizes.GetEnumerator()) {
New-FloxIcon $entry.Value "$resRoot\$($entry.Key)\ic_launcher.png"
}

New-FloxBanner 640 360 "$resRoot\drawable-xhdpi\banner.png"
New-FloxBanner 320 180 "$resRoot\drawable\banner.png"

if (Test-Path $manifestPath) {
$xml = Get-Content $manifestPath -Raw
if ($xml -notmatch 'android:banner=') {
$xml = $xml -replace '(<application\b[^>]*?)(>)', '$1 android:banner="@drawable/banner"$2'
Set-Content -Path $manifestPath -Value $xml -NoNewline
}
}
Write-Output "Generated FLOX TV banner and launcher icons."
