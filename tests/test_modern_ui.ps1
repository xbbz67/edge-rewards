param([single]$TextScale=1, [string]$PreviewPath)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$root = Split-Path -Parent $PSScriptRoot
$script:accountId = 'default'
$script:accounts = [pscustomobject]@{accounts=@([pscustomobject]@{id='default';name='Tài khoản kiểm tra'})}
$form = New-Object Windows.Forms.Form
. (Join-Path $root 'app\ui\layout.ps1')
$form.StartPosition='Manual'
$form.Location=New-Object Drawing.Point(-20000,-20000)
$form.ShowInTaskbar=$false
function Assert-Ui($condition, [string]$message) { if (-not $condition) { throw $message } }
function Resize-Text($parent) {
    foreach ($child in $parent.Controls) {
        Resize-Text $child
        $child.Font=New-Object Drawing.Font($child.Font.FontFamily, ($child.Font.Size*$TextScale), $child.Font.Style)
    }
}
function Assert-TextLayout($parent) {
    foreach ($child in $parent.Controls) {
        if (-not $parent.AutoScroll -and $parent -isnot [Windows.Forms.Form]) {
            Assert-Ui ($child.Left -ge 0 -and $child.Top -ge 0 -and $child.Right -le $parent.ClientSize.Width -and $child.Bottom -le $parent.ClientSize.Height) ('Nested control clipped: ' + $child.GetType().Name + ' ' + $child.Text + ' ' + $child.Bounds + ' in ' + $parent.GetType().Name + ' ' + $parent.ClientSize)
        }
        if ($child -is [Windows.Forms.Label] -and $child.AutoSize) {
            $preferred=$child.GetPreferredSize((New-Object Drawing.Size($child.Width,0)))
            Assert-Ui ($child.Height -ge $preferred.Height) ('Text clipped: ' + $child.Text)
        }
        if ($child -is [Windows.Forms.TableLayoutPanel] -or $child -is [Windows.Forms.FlowLayoutPanel]) {
            $children=@($child.Controls)
            for($i=0;$i -lt $children.Count;$i++) {
                for($j=$i+1;$j -lt $children.Count;$j++) {
                    Assert-Ui (-not $children[$i].Bounds.IntersectsWith($children[$j].Bounds)) ('Overlapping controls: ' + $children[$i].Text + ' / ' + $children[$j].Text)
                }
            }
        }
        Assert-TextLayout $child
    }
}
try {
    if ($TextScale -ne 1) { Resize-Text $form }
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
    Assert-Ui ($searches.Value -eq 30 -and $delay.Value -eq 15) 'Default numeric values changed.'
    Assert-Ui ($form.Font.FontFamily.Name -eq 'Be Vietnam Pro') 'Bundled Vietnamese body font failed to load.'
    Assert-Ui ($run.Font.FontFamily.Name -eq 'Be Vietnam Pro SemiBold') 'Bundled heading/button font failed to load.'
    Assert-Ui ($log.Font.FontFamily.Name -eq 'Be Vietnam Pro') 'Activity log font differs from body font.'
    $savedImage=$appearanceImage
    Set-AppWallpaper (Join-Path $root 'assets\background.jpg')
    Assert-Ui ($hero.Image -eq $appearanceImage -and $appearanceImage -ne $savedImage) 'Wallpaper change did not update artwork.'
    Assert-Ui ($wallpaper -is [EdgeRewards.UI.WallpaperPanel]) 'Blurred wallpaper host is missing.'
    Assert-Ui ($changeWallpaper.Text -eq 'Đổi ảnh nền') 'Wallpaper picker is missing.'
    $searches.UpButton()
    Assert-Ui ($searches.Value -eq 31) 'Plus button did not increase the value.'
    $searches.Value=60
    $searches.UpButton()
    Assert-Ui ($searches.Value -eq 60) 'Stepper exceeded maximum.'
    $searches.Value=0
    $searches.DownButton()
    Assert-Ui ($searches.Value -eq 0) 'Stepper went below minimum.'
    $delay.Value=5
    $delay.DownButton()
    Assert-Ui ($delay.Value -eq 5) 'Delay went below minimum.'
    $autoStop.Checked=$false
    Assert-Ui (-not $searches.Enabled) 'Toggle did not disable extra searches.'
    $autoStop.Checked=$true
    Assert-Ui $searches.Enabled 'Toggle did not enable extra searches.'
    foreach ($state in @('running','waiting','stopping','stopped','error','idle')) { Set-UiState $state }
    Assert-Ui ($stateText.Text -like '*Sẵn sàng') 'State badge did not return to ready.'
    $accountLabel.Text='Tài khoản cá nhân có tên dài để kiểm tra xuống dòng'
    $accountEmail.Text='very.long.account.for.layout.testing@example.org'
    $identityStatus.Text='Đã xác nhận trong phiên hiện tại'
    $status.Text='Đang kiểm tra nhiệm vụ còn thiếu và cập nhật tiến độ. Nội dung trạng thái dài phải tự xuống dòng để không che nút và nhật ký bên dưới.'
    foreach ($size in @((New-Object Drawing.Size(900,600)), (New-Object Drawing.Size(1180,779)), (New-Object Drawing.Size(1440,900)))) {
        $form.Size=$size
        $form.PerformLayout()
        [Windows.Forms.Application]::DoEvents()
        foreach ($control in @($accountLabel,$changeAccount,$login,$searches,$delay,$autoStop,$run,$stop,$resume,$folder,$status,$log,$statePanel,$fields)) {
            Assert-Ui ($control.Left -ge 0 -and $control.Top -ge 0 -and $control.Right -le $control.Parent.ClientSize.Width -and $control.Bottom -le $control.Parent.ClientSize.Height) ('Control clipped at ' + $size + ': ' + $control.GetType().Name + ' ' + $control.Text)
        }
        foreach($control in @($checkUpdate,$versionLabel)){
            $clientOrigin=$form.PointToClient($control.PointToScreen([Drawing.Point]::Empty))
            $clientBounds=New-Object Drawing.Rectangle($clientOrigin,$control.Size)
            Assert-Ui ($form.ClientRectangle.Contains($clientBounds)) ('Update footer hidden at '+$size+': '+$control.Text+' '+$clientBounds)
        }
        Assert-Ui ($log.Height -ge 65) 'Log became too short at minimum window size.'
        Assert-TextLayout $form
    }
    $log.AppendText("`r`nTest log entry")
    # Exercise repainting during live status changes, rather than only initial layout.
    $form.Size=New-Object Drawing.Size(1180,779)
    [Windows.Forms.Application]::DoEvents()
    $before=New-Object Drawing.Bitmap($autoStop.Width,$autoStop.Height)
    try {
        $autoStop.DrawToBitmap($before,(New-Object Drawing.Rectangle(0,0,$before.Width,$before.Height)))
        foreach($message in @('Đang mở Edge để đăng nhập...','Đã lưu đăng nhập. Bấm Bắt đầu để chạy.','Chạy bị lỗi. Xem nhật ký bên dưới và error.log trong Báo cáo.')) {
            $status.Text=$message; Set-UiState 'waiting'
            $log.AppendText("`r`n"+$message)
            $run.Enabled=-not $run.Enabled; $folder.Enabled=-not $folder.Enabled
            $form.Refresh(); [Windows.Forms.Application]::DoEvents()
            $after=New-Object Drawing.Bitmap($autoStop.Width,$autoStop.Height)
            try {
                $autoStop.DrawToBitmap($after,(New-Object Drawing.Rectangle(0,0,$after.Width,$after.Height)))
                for($y=0;$y -lt $before.Height;$y++) {
                    for($x=0;$x -lt $before.Width;$x++) {
                        Assert-Ui ($before.GetPixel($x,$y).ToArgb() -eq $after.GetPixel($x,$y).ToArgb()) 'Status or button text leaked into checkbox painting.'
                    }
                }
            } finally {$after.Dispose()}
            Assert-TextLayout $form
        }
    } finally {$before.Dispose()}
    Assert-Ui ($log.Text.Contains('Test log entry') -and $log.ReadOnly) 'Activity log is not readable/appending.'
    if ($PreviewPath) {
        Set-AppWallpaper (Join-Path $root 'assets\calm-lake.jpg')
        $accountLabel.Text='Tài khoản hiện tại'
        $status.Text='Chưa có lượt chạy. Bấm Bắt đầu khi bạn sẵn sàng.'
        $searches.Value=30; $delay.Value=15; $run.Enabled=$true; $folder.Enabled=$true
        $log.Text='Nhật ký sẽ xuất hiện ở đây khi bạn bắt đầu.'
        Set-UiState 'idle'
        $form.Size=New-Object Drawing.Size(1220,800)
        [Windows.Forms.Application]::DoEvents()
        Assert-TextLayout $form
        $bitmap=New-Object Drawing.Bitmap($form.Width,$form.Height)
        try { $form.DrawToBitmap($bitmap,(New-Object Drawing.Rectangle(0,0,$form.Width,$form.Height))); $bitmap.Save($PreviewPath) } finally { $bitmap.Dispose() }
    }
    Write-Output 'UI: native inputs, limits, checkbox, badges, long text and three window sizes passed.'
} finally {
    $form.Dispose()
    if ($appearanceImage) { $appearanceImage.Dispose() }
}
