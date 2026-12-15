param(
  [string]$OutputPath,
  [int]$Columns = 6,
  [int]$Rows = 2,
  [int]$CellSize = 160,
  [int]$Gap = 18,
  [int]$Padding = 16,
  [int]$CornerRadius = 32,
  [string]$OverflowText = "+32"
)

$ErrorActionPreference = "Stop"

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$mediaRoot = Join-Path $repoRoot "archive\media"

if (-not $OutputPath) {
  $OutputPath = Join-Path $mediaRoot "logo_grid.webp"
}

$icons = @(
  "logo_andios",
  "logo_disk",
  "logo_eclipse",
  "logo_gadget",
  "logo_mint",
  "logo_rhombus",
  "logo_ribbons",
  "logo_shapes",
  "logo_stack",
  "logo_texty",
  "logo_ubu"
)

Add-Type -AssemblyName System.Drawing

function New-RoundedRectanglePath {
  param(
    [System.Drawing.RectangleF]$Rectangle,
    [float]$Radius
  )

  $diameter = $Radius * 2
  $path = [System.Drawing.Drawing2D.GraphicsPath]::new()

  $path.AddArc($Rectangle.X, $Rectangle.Y, $diameter, $diameter, 180, 90)
  $path.AddArc($Rectangle.Right - $diameter, $Rectangle.Y, $diameter, $diameter, 270, 90)
  $path.AddArc($Rectangle.Right - $diameter, $Rectangle.Bottom - $diameter, $diameter, $diameter, 0, 90)
  $path.AddArc($Rectangle.X, $Rectangle.Bottom - $diameter, $diameter, $diameter, 90, 90)
  $path.CloseFigure()

  return $path
}

function Draw-RoundedRectangle {
  param(
    [System.Drawing.Graphics]$Graphics,
    [System.Drawing.RectangleF]$Rectangle,
    [System.Drawing.Color]$Color,
    [float]$Radius
  )

  $path = New-RoundedRectanglePath -Rectangle $Rectangle -Radius $Radius
  $brush = [System.Drawing.SolidBrush]::new($Color)

  try {
    $Graphics.FillPath($brush, $path)
  } finally {
    $brush.Dispose()
    $path.Dispose()
  }
}

function Draw-ContainedImage {
  param(
    [System.Drawing.Graphics]$Graphics,
    [System.Drawing.Image]$Image,
    [System.Drawing.RectangleF]$Bounds
  )

  $scale = [Math]::Min($Bounds.Width / $Image.Width, $Bounds.Height / $Image.Height)
  $width = $Image.Width * $scale
  $height = $Image.Height * $scale
  $x = $Bounds.X + (($Bounds.Width - $width) / 2)
  $y = $Bounds.Y + (($Bounds.Height - $height) / 2)
  $target = [System.Drawing.RectangleF]::new($x, $y, $width, $height)

  $Graphics.DrawImage($Image, $target)
}

function Resolve-IconSource {
  param([string]$BaseName)

  foreach ($ext in @(".png", ".webp")) {
    $candidate = Join-Path $mediaRoot ($BaseName + $ext)
    if (Test-Path -LiteralPath $candidate) {
      return $candidate
    }
  }

  throw "Missing icon source for: $BaseName"
}

$ffmpeg = Get-Command ffmpeg -ErrorAction SilentlyContinue
$magick = Get-Command magick -ErrorAction SilentlyContinue
$tempFiles = [System.Collections.Generic.List[string]]::new()

$width = ($Padding * 2) + ($Columns * $CellSize) + (($Columns - 1) * $Gap)
$height = ($Padding * 2) + ($Rows * $CellSize) + (($Rows - 1) * $Gap)
$bitmap = [System.Drawing.Bitmap]::new($width, $height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)

try {
  $graphics.Clear([System.Drawing.Color]::Transparent)
  $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit

  $overflowColor = [System.Drawing.Color]::FromArgb(120, 33, 26, 21)
  $textColor = [System.Drawing.Color]::FromArgb(220, 242, 232, 223)

  for ($index = 0; $index -lt ($Rows * $Columns); $index++) {
    $column = $index % $Columns
    $row = [Math]::Floor($index / $Columns)
    $x = $Padding + ($column * ($CellSize + $Gap))
    $y = $Padding + ($row * ($CellSize + $Gap))
    $tileRect = [System.Drawing.RectangleF]::new($x, $y, $CellSize, $CellSize)
    $isOverflowTile = $index -eq (($Rows * $Columns) - 1)

    if ($isOverflowTile) {
      $badgeInset = [Math]::Round($CellSize * 0.06)
      $badgeRect = [System.Drawing.RectangleF]::new(
        $x + $badgeInset,
        $y + $badgeInset,
        $CellSize - ($badgeInset * 2),
        $CellSize - ($badgeInset * 2)
      )
      Draw-RoundedRectangle `
        -Graphics $graphics `
        -Rectangle $badgeRect `
        -Color $overflowColor `
        -Radius $CornerRadius

      $fontSize = [Math]::Round($CellSize * 0.275)
      $font = [System.Drawing.Font]::new("Segoe UI", $fontSize, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
      $brush = [System.Drawing.SolidBrush]::new($textColor)
      $format = [System.Drawing.StringFormat]::new()
      $format.Alignment = [System.Drawing.StringAlignment]::Center
      $format.LineAlignment = [System.Drawing.StringAlignment]::Center

      try {
        $graphics.DrawString($OverflowText, $font, $brush, $badgeRect, $format)
      } finally {
        $format.Dispose()
        $brush.Dispose()
        $font.Dispose()
      }

      continue
    }

    $iconPath = Resolve-IconSource -BaseName $icons[$index]
    $loadPath = $iconPath

    if ([IO.Path]::GetExtension($iconPath).ToLowerInvariant() -eq ".webp") {
      $decodedPng = [IO.Path]::ChangeExtension([IO.Path]::GetTempFileName(), ".png")
      $tempFiles.Add($decodedPng)
      if ($ffmpeg) {
        & $ffmpeg.Source -y -loglevel error -i $iconPath $decodedPng
      } elseif ($magick) {
        & $magick.Source $iconPath $decodedPng
      } else {
        throw "Decoding WebP icons requires ffmpeg or ImageMagick."
      }
      if ($LASTEXITCODE -ne 0) { throw "Failed to decode $iconPath" }
      $loadPath = $decodedPng
    }

    $image = [System.Drawing.Image]::FromFile($loadPath)
    try {
      $iconInset = [Math]::Round($CellSize * 0.08)
      $iconBounds = [System.Drawing.RectangleF]::new(
        $x + $iconInset,
        $y + $iconInset,
        $CellSize - ($iconInset * 2),
        $CellSize - ($iconInset * 2)
      )
      Draw-ContainedImage -Graphics $graphics -Image $image -Bounds $iconBounds
    } finally {
      $image.Dispose()
    }
  }

  $outputDirectory = Split-Path -Parent $OutputPath
  if ($outputDirectory -and -not (Test-Path -LiteralPath $outputDirectory)) {
    New-Item -ItemType Directory -Path $outputDirectory | Out-Null
  }

  $extension = [IO.Path]::GetExtension($OutputPath).ToLowerInvariant()
  if ($extension -eq ".webp") {
    $tempPng = [IO.Path]::ChangeExtension([IO.Path]::GetTempFileName(), ".png")
    $tempFiles.Add($tempPng)
    $bitmap.Save($tempPng, [System.Drawing.Imaging.ImageFormat]::Png)

    if ($ffmpeg) {
      & $ffmpeg.Source -y -loglevel error -i $tempPng -c:v libwebp -quality 90 -compression_level 6 $OutputPath
    } elseif ($magick) {
      & $magick.Source $tempPng $OutputPath
    } else {
      throw "Writing WebP requires ffmpeg or ImageMagick."
    }
    if ($LASTEXITCODE -ne 0) { throw "Failed to encode $OutputPath" }
  } else {
    $bitmap.Save($OutputPath, [System.Drawing.Imaging.ImageFormat]::Png)
  }

  Write-Host "Wrote $OutputPath ($($width)x$($height))"
} finally {
  $graphics.Dispose()
  $bitmap.Dispose()
  foreach ($tmp in $tempFiles) {
    if (Test-Path -LiteralPath $tmp) {
      Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
  }
}
