[CmdletBinding()]
param([switch]$Rebuild)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'validate.ps1')
Add-Type -AssemblyName PresentationCore
$assets = Join-Path (Split-Path -Parent $PSScriptRoot) 'assets'
$classic = Join-Path $assets 'source\capsflow-ghost.ico'
$artwork = Join-Path $assets 'source\capsflow-ghost.png'
$icon = Join-Path $assets 'capsflow.ico'
$ahkIcon = Join-Path $assets 'capsflow-ahk.ico'
$sizes = @(16, 20, 24, 28, 32, 40, 48, 64, 96, 128, 256)

# StarGate 原文件的 SHA-256。重建只写多尺寸图标，保留原稿和启动音。
if ((Get-AhkFileHash $classic).Hash -ne '13DB5098D6E50B824D7D4A847B8A602E6B00357F65F3BCCF087F3CDE752C6EDA') {
    throw '16 像素图标与 StarGate 原版不一致。'
}
if ((Get-AhkFileHash (Join-Path $assets 'startup.wav')).Hash -ne '66F59A535D73D2823096397767DDB19C3F1459F5C86919C3063C2575C389A897') {
    throw '启动音与 StarGate 原版不一致。'
}

function Get-IconPng {
    param([string]$Path, [int]$Size)
    $image = [Windows.Media.Imaging.BitmapImage]::new()
    $image.BeginInit()
    $image.UriSource = [Uri]::new($Path)
    $image.DecodePixelWidth = $Size
    $image.EndInit()
    $encoder = [Windows.Media.Imaging.PngBitmapEncoder]::new()
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($image))
    $stream = [IO.MemoryStream]::new()
    try {
        $encoder.Save($stream)
        return ,$stream.ToArray()
    } finally { $stream.Dispose() }
}

# Windows 会优先选用色深较高的帧。把原图无损转成 32 位，防止 16 像素托盘拿到缩小的大图。
function New-CapsFlowIcon {
    param([string]$ArtworkPath, [string]$SmallPath)
    $frames = [Collections.Generic.List[byte[]]]::new()
    foreach ($size in $sizes) {
        $source = if ($size -eq 16) { $SmallPath } else { $ArtworkPath }
        $frames.Add((Get-IconPng $source $size))
    }
    $stream = [IO.MemoryStream]::new()
    $writer = [IO.BinaryWriter]::new($stream)
    try {
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]$sizes.Count)
        $offset = 6 + 16 * $sizes.Count
        for ($i = 0; $i -lt $sizes.Count; $i++) {
            $side = $sizes[$i] % 256 # ICO 用 0 表示 256 像素
            $writer.Write([byte[]]@($side, $side, 0, 0))
            $writer.Write([uint16]1)
            $writer.Write([uint16]32)
            $writer.Write($frames[$i].Length)
            $writer.Write($offset)
            $offset += $frames[$i].Length
        }
        foreach ($frame in $frames) { $writer.Write($frame) }
        return ,$stream.ToArray()
    } finally { $writer.Dispose() }
}

function Read-CapsFlowIcon {
    param([string]$Path)
    $decoder = [Windows.Media.Imaging.IconBitmapDecoder]::new([Uri]::new($Path), 'None', 'OnLoad')
    if (($decoder.Frames.PixelWidth -join ',') -ne ($sizes -join ',') -or
        ($decoder.Frames.PixelHeight -join ',') -ne ($sizes -join ',')) {
        throw "图标尺寸不完整：$Path"
    }
    $pixels = [byte[]]::new(16 * 16 * 4)
    $decoder.Frames[0].CopyPixels($pixels, 64, 0)
    return ,$pixels
}

if ($Rebuild) {
    $green = Join-Path $assets 'source\capsflow-ahk.png'
    [IO.File]::WriteAllBytes($icon, (New-CapsFlowIcon $artwork $classic))
    [IO.File]::WriteAllBytes($ahkIcon, (New-CapsFlowIcon $green $green))
}
$actual = Read-CapsFlowIcon $icon
$ahkPixels = Read-CapsFlowIcon $ahkIcon
if ([Collections.StructuralComparisons]::StructuralEqualityComparer.Equals($ahkPixels, $actual)) {
    throw 'AHK 和 AhkBridge 应使用不同的托盘图标。'
}
$original = [Windows.Media.Imaging.IconBitmapDecoder]::new([Uri]::new($classic), 'None', 'OnLoad')
$expected = [byte[]]::new(16 * 16 * 4)
$original.Frames[0].CopyPixels($expected, 64, 0)
if ([BitConverter]::ToUInt16([IO.File]::ReadAllBytes($icon), 12) -ne 32 -or
    -not [Collections.StructuralComparisons]::StructuralEqualityComparer.Equals($expected, $actual)) {
    throw '16 像素托盘图标必须使用 32 位色深并保留原始像素。'
}
Write-Host "通过：AHK 和 AhkBridge 两套图标各 $($sizes.Count) 种尺寸，原版启动音一致。"
