param([switch]$Baseline, [single]$TextScale=1)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$root=Split-Path -Parent $PSScriptRoot
$script:accountId='default'
$script:accounts=[pscustomobject]@{accounts=@([pscustomobject]@{id='default';name='Test account'})}
$form=New-Object Windows.Forms.Form
$form.Text='Edge Rewards - isolated appearance test'
. (Join-Path $root 'app\ui\layout.ps1')
$form.Text='Edge Rewards - isolated appearance test'
$form.StartPosition='Manual'; $form.Location=New-Object Drawing.Point(40,40)
$form.TopMost=$true; $form.ShowInTaskbar=$false
$failures=New-Object 'Collections.Generic.List[string]'
$previousPointer=[Windows.Forms.Cursor]::Position
function Scale-TestText($parent) {
    foreach($child in $parent.Controls){
        Scale-TestText $child
        $child.Font=New-Object Drawing.Font($child.Font.FontFamily,($child.Font.Size*$TextScale),$child.Font.Style)
    }
}
if($TextScale -ne 1){Scale-TestText $form}
function Pump-Paint {
    $deadline=[DateTime]::UtcNow.AddMilliseconds(250)
    do {
        [Windows.Forms.Application]::DoEvents()
        [Threading.Thread]::Sleep(10)
    } while([DateTime]::UtcNow -lt $deadline)
}
function Capture-TestClient([string]$path) {
    $origin=$form.PointToScreen([Drawing.Point]::Empty)
    # Dismiss taskbar hover thumbnails before copying this app's client pixels.
    # A system thumbnail can sit above even a topmost test window.
    [Windows.Forms.Cursor]::Position=New-Object Drawing.Point(($origin.X+[int]($form.ClientSize.Width/2)),($origin.Y+10))
    Pump-Paint
    $bounds=New-Object Drawing.Rectangle($origin,$form.ClientSize)
    $screen=[Windows.Forms.Screen]::FromControl($form).Bounds
    if(-not $screen.Contains($bounds)){throw ('Test client is outside the screen; refusing capture: '+$bounds)}
    $bitmap=New-Object Drawing.Bitmap($form.ClientSize.Width,$form.ClientSize.Height)
    $graphics=[Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.CopyFromScreen($origin,[Drawing.Point]::Empty,$form.ClientSize,[Drawing.CopyPixelOperation]::SourceCopy)
        $bitmap.Save($path,[Drawing.Imaging.ImageFormat]::Png)
    } finally {$graphics.Dispose()}
    return $bitmap
}
function Pixel-Different($first,$second,[int]$x,[int]$y) {
    return $first.GetPixel($x,$y).ToArgb() -ne $second.GetPixel($x,$y).ToArgb()
}
try {
    $form.Show(); $form.Activate(); Pump-Paint
    $phases=@(
        @{name='01-normal'; width=1220; height=800; maximized=$false; state='idle'},
        @{name='02-maximized'; width=0; height=0; maximized=$true; state='running'},
        @{name='03-small'; width=960; height=700; maximized=$false; state='waiting'},
        @{name='04-maximized'; width=0; height=0; maximized=$true; state='error'},
        @{name='05-restored'; width=1220; height=800; maximized=$false; state='idle'}
    )
    $index=0
    foreach($phase in $phases) {
        if($phase.maximized){$form.WindowState='Maximized'}
        else {
            $form.WindowState='Normal'
            $form.Size=New-Object Drawing.Size($phase.width,$phase.height)
            $form.Location=New-Object Drawing.Point(40,40)
        }
        $status.Text=('Appearance test '+$phase.name+': checking resize, text and repaint.')
        Set-UiState $phase.state
        Update-AccountIdentityDisplay ([pscustomobject]@{profile_id='default';name='Test User';email=('test'+$index+'@example.org');status='verified'})
        $log.AppendText("`r`n"+$status.Text)
        $autoStop.Checked=($index % 2 -eq 0)
        $form.ActiveControl=$null
        Pump-Paint
        $beforePath=Join-Path $root ('data\appearance-live-'+$phase.name+'-before.png')
        $afterPath=Join-Path $root ('data\appearance-live-'+$phase.name+'-after.png')
        $before=Capture-TestClient $beforePath
        try {
            $form.Invalidate($true); $form.Refresh(); Pump-Paint
            $after=Capture-TestClient $afterPath
            try {
                if($before.Size -ne $after.Size){throw 'Client dimensions changed while comparing paint.'}
                $backdropChanges=0
                # The outer padding is guaranteed to be backdrop, never account data.
                for($y=4;$y -lt $before.Height-4;$y+=16) {
                    foreach($x in @(4,($before.Width-5))) {
                        if(Pixel-Different $before $after $x $y){$backdropChanges++}
                    }
                }
                for($x=4;$x -lt $before.Width-4;$x+=16) {
                    foreach($y in @(4,($before.Height-5))) {
                        if(Pixel-Different $before $after $x $y){$backdropChanges++}
                    }
                }
                $checkOrigin=$form.PointToClient($autoStop.PointToScreen([Drawing.Point]::Empty))
                $checkBounds=New-Object Drawing.Rectangle($checkOrigin,$autoStop.ClientSize)
                $visibleCheck=[Drawing.Rectangle]::Intersect($checkBounds,(New-Object Drawing.Rectangle([Drawing.Point]::Empty,$form.ClientSize)))
                if($visibleCheck.Width -le 0 -or $visibleCheck.Height -le 0){throw 'Checkbox is outside the visible test client.'}
                $checkboxChanges=0
                for($y=$visibleCheck.Top;$y -lt $visibleCheck.Bottom;$y+=2) {
                    for($x=$visibleCheck.Left;$x -lt $visibleCheck.Right;$x+=2) {
                        if(Pixel-Different $before $after $x $y){$checkboxChanges++}
                    }
                }
                $result=('{0}: backdrop changed={1}; checkbox changed={2}; client={3}x{4}' -f $phase.name,$backdropChanges,$checkboxChanges,$before.Width,$before.Height)
                Write-Output $result
                if($backdropChanges -gt 0 -or $checkboxChanges -gt 0){$failures.Add($result)}
            } finally {$after.Dispose()}
        } finally {$before.Dispose()}
        $index++
    }
    if($failures.Count -gt 0) {
        if($Baseline){Write-Output ('BASELINE recorded '+$failures.Count+' phase(s) with stale appearance.')}
        else{throw ('Live appearance changed after forced repaint: '+($failures -join '; '))}
    } else {Write-Output 'Live appearance: normal/maximize/small/maximize/restore stayed stable before and after forced repaint.'}
} finally {
    $form.Dispose()
    [Windows.Forms.Cursor]::Position=$previousPointer
    if($appearanceImage){$appearanceImage.Dispose()}
}
