# Generates the IPTV Lite app icon set with System.Drawing.
# Run from Windows PowerShell: powershell -ExecutionPolicy Bypass -File .\tools\make-icons.ps1
Add-Type -AssemblyName System.Drawing

$root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "..\IPTVLite\Assets.xcassets\AppIcon.appiconset"))
New-Item -ItemType Directory -Force -Path $root | Out-Null

function New-RoundedPath([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = [float]($r * 2)
    $path.AddArc($x, $y, $d, $d, 180, 90)
    $path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

$size = 1024
$bitmap = New-Object System.Drawing.Bitmap($size, $size)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
$graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

$background = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 11, 13, 18))
$graphics.FillRectangle($background, 0, 0, $size, $size)
$background.Dispose()

$rect = New-Object System.Drawing.RectangleF(76, 76, 872, 872)
$gradient = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
    $rect,
    [System.Drawing.Color]::FromArgb(255, 47, 128, 237),
    [System.Drawing.Color]::FromArgb(255, 155, 81, 224),
    45.0)
$tile = New-RoundedPath 76 76 872 872 188
$graphics.FillPath($gradient, $tile)
$gradient.Dispose()
$tile.Dispose()

$white = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 255, 255, 255))
$screen = New-RoundedPath 244 292 536 360 42
$pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(245, 255, 255, 255), 26)
$pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
$graphics.DrawPath($pen, $screen)

$points = [System.Drawing.PointF[]]@(
    (New-Object System.Drawing.PointF(448, 382)),
    (New-Object System.Drawing.PointF(448, 562)),
    (New-Object System.Drawing.PointF(626, 472))
)
$graphics.FillPolygon($white, $points)

$white.Dispose()
$pen.Dispose()
$screen.Dispose()

$iconPath = Join-Path $root "Icon-1024.png"
$bitmap.Save($iconPath, [System.Drawing.Imaging.ImageFormat]::Png)

function Save-Icon([int]$pixels, [string]$name) {
    $target = New-Object System.Drawing.Bitmap($pixels, $pixels)
    $targetGraphics = [System.Drawing.Graphics]::FromImage($target)
    $targetGraphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $targetGraphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $targetGraphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $targetGraphics.DrawImage($bitmap, 0, 0, $pixels, $pixels)
    $output = Join-Path $root $name
    $target.Save($output, [System.Drawing.Imaging.ImageFormat]::Png)
    $targetGraphics.Dispose()
    $target.Dispose()
    Write-Host "Created $name"
}

Save-Icon 20 "Icon-20.png"
Save-Icon 40 "Icon-20@2x.png"
Save-Icon 29 "Icon-29.png"
Save-Icon 58 "Icon-29@2x.png"
Save-Icon 40 "Icon-40.png"
Save-Icon 80 "Icon-40@2x.png"
Save-Icon 76 "Icon-76.png"
Save-Icon 152 "Icon-76@2x.png"
Save-Icon 167 "Icon-83.5@2x.png"

$graphics.Dispose()
$bitmap.Dispose()
Write-Host "App icon set written to $root"
