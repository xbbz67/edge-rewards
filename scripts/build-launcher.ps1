param([string]$ImagePath, [switch]$ChooseIcon)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
$root = Split-Path -Parent $PSScriptRoot
$assets = Join-Path $root 'assets'
$iconPath = Join-Path $assets 'app.ico'
if ($ChooseIcon) {
    $picker = New-Object Windows.Forms.OpenFileDialog
    $picker.Title = 'Chọn ảnh icon cho Edge Rewards.exe'
    $picker.Filter = 'Ảnh và icon (*.png;*.jpg;*.jpeg;*.bmp;*.ico)|*.png;*.jpg;*.jpeg;*.bmp;*.ico'
    try {
        if ($picker.ShowDialog() -ne [Windows.Forms.DialogResult]::OK) { return }
        $ImagePath = $picker.FileName
    } finally { $picker.Dispose() }
}
if (-not $ImagePath) {
    $candidate = Join-Path $assets 'app-icon.png'
    if (Test-Path -LiteralPath $candidate) { $ImagePath = $candidate }
}
if ($ImagePath) {
    $sourcePath = (Resolve-Path -LiteralPath $ImagePath).Path
    if ([IO.Path]::GetExtension($sourcePath) -ieq '.ico') {
        if ($sourcePath -ne $iconPath) { Copy-Item -LiteralPath $sourcePath -Destination $iconPath -Force }
    } else {
        $source = [Drawing.Image]::FromFile($sourcePath)
        $images = New-Object 'Collections.Generic.List[byte[]]'
        $sizes = @(16, 24, 32, 48, 64, 128, 256)
        try {
            foreach ($size in $sizes) {
                $bitmap = New-Object Drawing.Bitmap($size, $size)
                $graphics = [Drawing.Graphics]::FromImage($bitmap)
                $memory = New-Object IO.MemoryStream
                try {
                    $graphics.Clear([Drawing.Color]::Transparent)
                    $graphics.InterpolationMode = 'HighQualityBicubic'
                    $graphics.PixelOffsetMode = 'HighQuality'
                    $scale = [Math]::Min($size / $source.Width, $size / $source.Height)
                    $width = [int][Math]::Round($source.Width * $scale)
                    $height = [int][Math]::Round($source.Height * $scale)
                    $graphics.DrawImage($source, [int](($size-$width)/2), [int](($size-$height)/2), $width, $height)
                    $bitmap.Save($memory, [Drawing.Imaging.ImageFormat]::Png)
                    $images.Add($memory.ToArray())
                } finally { $graphics.Dispose(); $bitmap.Dispose(); $memory.Dispose() }
            }
        } finally { $source.Dispose() }
        $stream = [IO.File]::Create($iconPath)
        $writer = New-Object IO.BinaryWriter($stream)
        try {
            $writer.Write([UInt16]0); $writer.Write([UInt16]1); $writer.Write([UInt16]$sizes.Count)
            $offset = 6 + 16 * $sizes.Count
            for ($i=0; $i -lt $sizes.Count; $i++) {
                $dimension = if ($sizes[$i] -eq 256) { 0 } else { $sizes[$i] }
                $writer.Write([byte]$dimension); $writer.Write([byte]$dimension)
                $writer.Write([byte]0); $writer.Write([byte]0)
                $writer.Write([UInt16]1); $writer.Write([UInt16]32)
                $writer.Write([UInt32]$images[$i].Length); $writer.Write([UInt32]$offset)
                $offset += $images[$i].Length
            }
            foreach ($bytes in $images) { $writer.Write([byte[]]$bytes) }
        } finally { $writer.Dispose() }
    }
}
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $compiler)) { $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
$arguments = @('/nologo', '/target:winexe', '/optimize+', '/reference:System.Windows.Forms.dll', ('/out:' + (Join-Path $root 'Edge Rewards.exe')))
if (Test-Path -LiteralPath $iconPath) { $arguments += '/win32icon:' + $iconPath }
$arguments += Join-Path $PSScriptRoot 'launcher\Start.cs'
& $compiler $arguments
if ($LASTEXITCODE -ne 0) { throw 'Build Edge Rewards.exe failed.' }
Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class RewardsIconRefresh { [DllImport("shell32.dll")] public static extern void SHChangeNotify(uint e, uint f, IntPtr a, IntPtr b); }'
[RewardsIconRefresh]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
if (Test-Path -LiteralPath $iconPath) {
    Write-Host 'Edge Rewards.exe đã được tạo với icon tùy chọn.'
} else {
    Write-Host 'Edge Rewards.exe đã được tạo. Chưa có ảnh icon: lưu assets/app-icon.png rồi tạo lại, hoặc mở scripts/SetIcon.cmd.'
}
if ($ChooseIcon) { [Windows.Forms.MessageBox]::Show('Đã đổi icon Edge Rewards.exe. Đóng và mở lại app để thấy icon mới.', 'Edge Rewards') | Out-Null }
