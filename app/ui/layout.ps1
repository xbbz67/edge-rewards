if (-not ('EdgeRewards.UI.ActionButton' -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot 'Controls.cs') -ReferencedAssemblies System.Windows.Forms,System.Drawing
}
function UiColor([string]$hex) { [Drawing.ColorTranslator]::FromHtml($hex) }
$uiBackground=UiColor '#172844'; $uiSurface=UiColor '#213D60'; $uiSurfaceAlt=UiColor '#18324F'
$uiText=UiColor '#F1F6FF'; $uiMuted=UiColor '#B2C5DE'; $uiBorder=UiColor '#426489'; $uiAccent=UiColor '#B6E4F2'
[EdgeRewards.UI.Typography]::Initialize((Join-Path $root 'assets\fonts'))
$form.Font=[EdgeRewards.UI.Typography]::Create(10,$false)
$form.AutoScaleDimensions=New-Object Drawing.SizeF(96,96); $form.AutoScaleMode='Dpi'
$form.BackColor=$uiBackground; $form.ForeColor=$uiText
$form.ClientSize=New-Object Drawing.Size(1220,760); $form.MinimumSize=New-Object Drawing.Size(900,600)
$form.StartPosition='CenterScreen'
$working=[Windows.Forms.Screen]::PrimaryScreen.WorkingArea
if($form.Width -gt $working.Width){$form.Width=[Math]::Max(900,$working.Width-16)}
if($form.Height -gt $working.Height){$form.Height=[Math]::Max(600,$working.Height-16)}
$form.Add_HandleCreated({[EdgeRewards.UI.WindowTheme]::Apply($form)})
function UiTable($parent,[int]$columns=1){
    $t=New-Object EdgeRewards.UI.SurfaceTable
    $t.ColumnCount=$columns; $t.RowCount=0; $t.AutoSize=$true; $t.AutoSizeMode='GrowAndShrink'; $t.Dock='Top'
    $t.Margin=New-Object Windows.Forms.Padding(0)
    for($i=0;$i -lt $columns;$i++){$null=$t.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',(100/$columns))))}
    if($parent){$parent.Controls.Add($t)}
    return $t
}
function UiRow($table,$control){
    $row=$table.RowCount; $table.RowCount++
    $null=$table.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize',0)))
    $table.Controls.Add($control,0,$row)
}
function UiText([string]$text,[single]$size=10,[bool]$bold=$false,[bool]$muted=$false){
    $l=New-Object Windows.Forms.Label; $l.Text=$text; $l.AutoSize=$true; $l.Dock='Fill'
    $l.BackColor=[Drawing.Color]::Transparent; $l.ForeColor=if($muted){$uiMuted}else{$uiText}
    $l.Font=[EdgeRewards.UI.Typography]::Create([Math]::Max(9,$size),$bold)
    $l.Margin=New-Object Windows.Forms.Padding(0,0,0,8)
    return $l
}
function UiButton([string]$text,[int]$width=110,[bool]$primary=$false){
    $b=New-Object EdgeRewards.UI.ActionButton
    $b.Text=$text; $b.Size=New-Object Drawing.Size($width,42); $b.MinimumSize=$b.Size
    $b.AutoSize=$true; $b.AutoSizeMode='GrowOnly'; $b.Padding=New-Object Windows.Forms.Padding(12,5,12,5)
    $b.Font=[EdgeRewards.UI.Typography]::Create(10,$true); $b.CornerRadius=18
    $b.Margin=New-Object Windows.Forms.Padding(0,0,8,8)
    if($primary){$b.BackColor=$uiAccent; $b.ForeColor=UiColor '#163552'; $b.BorderColor=$uiAccent}
    return $b
}
function UiFlow{
    $p=New-Object EdgeRewards.UI.SurfaceFlow
    $p.AutoSize=$true; $p.AutoSizeMode='GrowAndShrink'; $p.Dock='Fill'; $p.WrapContents=$true
    $p.Margin=New-Object Windows.Forms.Padding(0)
    return $p
}
function UiCard{
    $p=New-Object EdgeRewards.UI.RoundedPanel
    $p.AutoSize=$true; $p.AutoSizeMode='GrowAndShrink'; $p.Dock='Fill'; $p.CornerRadius=22
    $p.Padding=New-Object Windows.Forms.Padding(20); $p.Margin=New-Object Windows.Forms.Padding(0,0,0,18)
    return $p
}
$wallpaper=New-Object EdgeRewards.UI.WallpaperPanel; $wallpaper.Dock='Fill'; $form.Controls.Add($wallpaper)
$shell=New-Object EdgeRewards.UI.SurfaceTable
$shell.Dock='Fill'; $shell.ColumnCount=2; $shell.RowCount=1; $shell.Margin=New-Object Windows.Forms.Padding(0)
$null=$shell.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',264)))
$null=$shell.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
$null=$shell.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100))); $wallpaper.Controls.Add($shell)
$railHost=New-Object EdgeRewards.UI.SurfaceTable
$railHost.Dock='Fill'; $railHost.ColumnCount=1; $railHost.RowCount=2
$railHost.Margin=New-Object Windows.Forms.Padding(0)
$null=$railHost.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
$null=$railHost.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
$null=$railHost.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize',0)))
$shell.Controls.Add($railHost,0,0)
$rail=New-Object EdgeRewards.UI.SurfacePanel
$rail.Dock='Fill'; $rail.AutoScroll=$true; $rail.Padding=New-Object Windows.Forms.Padding(24,28,16,20)
$rail.Margin=New-Object Windows.Forms.Padding(0); $railHost.Controls.Add($rail,0,0)
$railLayout=UiTable $rail
$brand=UiTable $null; $brand.Margin=New-Object Windows.Forms.Padding(0,0,0,26)
UiRow $brand (UiText 'Rewards' 21 $true)
UiRow $brand (UiText 'M I C R O S O F T   E D G E' 8 $false $true)
UiRow $railLayout $brand
$overview=UiButton 'Tổng quan' 176
$overview.BackColor=UiColor '#356991'; $overview.BorderColor=UiColor '#638EBA'; $overview.Dock='Fill'
$overview.Margin=New-Object Windows.Forms.Padding(0,0,0,20)
UiRow $railLayout $overview
$accountCard=UiCard; $accountCard.Padding=New-Object Windows.Forms.Padding(18)
UiRow $railLayout $accountCard; $accountBody=UiTable $accountCard
UiRow $accountBody (UiText 'TÀI KHOẢN ĐANG DÙNG' 8 $true $true)
$selectedAccount=@($script:accounts.accounts|Where-Object{$_.id -eq $script:accountId})[0]
$accountLabel=UiText $selectedAccount.name 11.5 $true; $accountLabel.UseMnemonic=$false; UiRow $accountBody $accountLabel
$accountEmail=UiText 'Chưa xác định email Microsoft' 9 $false $true
$accountEmail.UseMnemonic=$false; UiRow $accountBody $accountEmail
$accountProfile=UiText ('Hồ sơ: '+$selectedAccount.name) 8.5 $false $true
$accountProfile.UseMnemonic=$false; UiRow $accountBody $accountProfile
$identityStatus=UiText 'Bấm Đăng nhập để nhận diện tài khoản.' 8.5 $false $true
UiRow $accountBody $identityStatus
. (Join-Path $PSScriptRoot 'account-identity.ps1')
Update-AccountIdentityDisplay -ReadSaved
$login=UiButton 'Đăng nhập' 140; $login.Dock='Fill'; $login.Margin=New-Object Windows.Forms.Padding(0,10,0,8)
$changeAccount=UiButton 'Đổi tài khoản' 140; $changeAccount.Dock='Fill'; $changeAccount.Margin=New-Object Windows.Forms.Padding(0)
UiRow $accountBody $login; UiRow $accountBody $changeAccount
$noteCard=UiCard; $noteCard.SurfaceColor=UiColor '#293C66'; $noteCard.BorderColor=UiColor '#465D88'
UiRow $railLayout $noteCard; $noteBody=UiTable $noteCard
UiRow $noteBody (UiText 'Theo nhịp của bạn' 11 $true)
UiRow $noteBody (UiText 'Đăng nhập, chọn cài đặt và bắt đầu khi bạn sẵn sàng.' 9.5 $false $true)
$changeWallpaper=UiButton 'Đổi ảnh nền' 160; $changeWallpaper.Dock='Fill'
$changeWallpaper.Margin=New-Object Windows.Forms.Padding(0,2,0,18); UiRow $railLayout $changeWallpaper
UiRow $railLayout (UiText 'Chỉ chạy khi bạn bấm Bắt đầu.' 8.5 $false $true)
$railFooter=UiTable $null
$railFooter.Padding=New-Object Windows.Forms.Padding(24,12,16,20)
$railHost.Controls.Add($railFooter,0,1)
$checkUpdate=UiButton 'Kiểm tra cập nhật' 160; $checkUpdate.Dock='Fill'
$checkUpdate.Margin=New-Object Windows.Forms.Padding(0,0,0,10); UiRow $railFooter $checkUpdate
$installedVersion='1.0.0'
try{$installedVersion=([IO.File]::ReadAllText((Join-Path $root 'app\version.json'))|ConvertFrom-Json).version}catch{}
$versionLabel=UiText ('Phiên bản '+$installedVersion) 8.5 $false $true; UiRow $railFooter $versionLabel
$content=New-Object EdgeRewards.UI.SurfacePanel
$content.Dock='Fill'; $content.AutoScroll=$true; $content.Padding=New-Object Windows.Forms.Padding(16,28,28,20)
$content.Margin=New-Object Windows.Forms.Padding(0); $shell.Controls.Add($content,1,0)
$main=UiTable $content
$header=UiTable $null 2; $header.ColumnStyles[0].Width=100; $header.ColumnStyles[1].SizeType='AutoSize'
$header.Margin=New-Object Windows.Forms.Padding(0,0,0,18)
$headerBody=UiTable $null
UiRow $headerBody (UiText 'Không gian của bạn' 9 $false $true)
UiRow $headerBody (UiText 'Chào ngày mới.' 24 $true)
$header.RowCount=1; $null=$header.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize',0)))
$header.Controls.Add($headerBody,0,0)
$statePanel=New-Object EdgeRewards.UI.RoundedPanel
$statePanel.Size=New-Object Drawing.Size(148,38); $statePanel.Anchor='Top,Right'; $statePanel.CornerRadius=19
$statePanel.Margin=New-Object Windows.Forms.Padding(12,16,0,0)
$stateText=New-Object Windows.Forms.Label
$stateText.Dock='Fill'; $stateText.TextAlign='MiddleCenter'; $stateText.BackColor=[Drawing.Color]::Transparent
$stateText.Font=[EdgeRewards.UI.Typography]::Create(9,$true); $statePanel.Controls.Add($stateText)
$header.Controls.Add($statePanel,1,0); UiRow $main $header
$hero=New-Object EdgeRewards.UI.SceneCard
$hero.Dock='Fill'; $hero.Margin=New-Object Windows.Forms.Padding(0,0,0,20)
UiRow $main $hero
$workspace=UiTable $null 2
$workspace.ColumnStyles[0].Width=44; $workspace.ColumnStyles[1].Width=56
$workspace.RowCount=1; $null=$workspace.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize',0)))
UiRow $main $workspace
$settings=UiCard; $settings.Dock='Top'; $settings.Margin=New-Object Windows.Forms.Padding(0,0,16,0)
$workspace.Controls.Add($settings,0,0); $settingsBody=UiTable $settings
UiRow $settingsBody (UiText 'Thiết lập lượt chạy' 12 $true)
$fields=UiTable $null 2; $fields.Margin=New-Object Windows.Forms.Padding(0,8,0,12)
$fields.RowCount=2
$null=$fields.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize',0)))
$null=$fields.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize',0)))
$searchHeading=UiText 'Số lượt tìm kiếm' 9 $false $true
$searchHeading.Margin=New-Object Windows.Forms.Padding(0,0,12,8)
$fields.Controls.Add($searchHeading,0,0)
$fields.Controls.Add((UiText 'Nghỉ mỗi lượt (giây)' 9 $false $true),1,0)
$searches=New-Object EdgeRewards.UI.NumberField; $searches.Minimum=0; $searches.Maximum=60; $searches.Value=30
$searches.FieldName='Số lượt tìm kiếm'
$delay=New-Object EdgeRewards.UI.NumberField; $delay.Minimum=5; $delay.Maximum=120; $delay.Value=15
$delay.FieldName='Thời gian nghỉ giữa lượt'
foreach($entry in @(@(0,$searches),@(1,$delay))){
    $number=$entry[1]; $number.Font=[EdgeRewards.UI.Typography]::Create(15,$true)
    $number.BackColor=$uiSurfaceAlt; $number.ForeColor=$uiText; $number.Dock='Fill'
    $number.Margin=New-Object Windows.Forms.Padding(0)
    if($entry[0] -eq 0){$number.Margin=New-Object Windows.Forms.Padding(0,0,12,0)}
    $fields.Controls.Add($number,$entry[0],1)
}
UiRow $settingsBody $fields
$autoStop=New-Object EdgeRewards.UI.SwitchField
$autoStop.Text='Làm cả search và quest rồi tự dừng'; $autoStop.Checked=$true; $autoStop.ForeColor=$uiText
$autoStop.Dock='Fill'; $autoStop.AutoSize=$true; $autoStop.Margin=New-Object Windows.Forms.Padding(0,2,0,18)
$autoStop.Add_CheckedChanged({$searches.Enabled=$autoStop.Checked}); UiRow $settingsBody $autoStop
$runAllAccounts=New-Object EdgeRewards.UI.SwitchField
$runAllAccounts.Text='Chạy lần lượt tất cả tài khoản'; $runAllAccounts.Checked=$true; $runAllAccounts.ForeColor=$uiText
$runAllAccounts.Dock='Fill'; $runAllAccounts.AutoSize=$true; $runAllAccounts.Margin=New-Object Windows.Forms.Padding(0,0,0,10)
UiRow $settingsBody $runAllAccounts
$queueProgress=UiText 'Mỗi tài khoản một lượt. Dừng sẽ hủy cả danh sách.' 9 $false $true
$queueProgress.UseMnemonic=$false
UiRow $settingsBody $queueProgress
$run=UiButton 'Bắt đầu' 168 $true; $run.Dock='Fill'; $run.MinimumSize=New-Object Drawing.Size(0,46)
$run.Margin=New-Object Windows.Forms.Padding(0,0,0,10); UiRow $settingsBody $run
$actions=UiFlow
$stop=UiButton 'Dừng' 96; $stop.Enabled=$false
$resume=UiButton 'Tiếp tục' 112; $resume.Enabled=$false; $resume.Margin=New-Object Windows.Forms.Padding(0,0,0,8)
$actions.Controls.AddRange(@($stop,$resume)); UiRow $settingsBody $actions
$activity=UiCard; $activity.Margin=New-Object Windows.Forms.Padding(0)
$workspace.Controls.Add($activity,1,0); $activityBody=UiTable $activity
$logHeader=UiTable $null 2; $logHeader.ColumnStyles[0].Width=100; $logHeader.ColumnStyles[1].SizeType='AutoSize'
$logHeader.RowCount=1; $null=$logHeader.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize',0)))
$heading=UiText 'Nhật ký hoạt động' 12 $true; $heading.TextAlign='MiddleLeft'
$folder=UiButton 'Báo cáo' 94; $folder.MinimumSize=New-Object Drawing.Size(94,34)
$folder.Margin=New-Object Windows.Forms.Padding(8,0,0,10)
$logHeader.Controls.Add($heading,0,0); $logHeader.Controls.Add($folder,1,0); UiRow $activityBody $logHeader
$status=UiText 'Chưa có lượt chạy. Bấm Bắt đầu khi bạn sẵn sàng.' 9.5 $false $true
UiRow $activityBody $status
$logFrame=UiCard; $logFrame.AutoSize=$false; $logFrame.Height=190
$logFrame.Padding=New-Object Windows.Forms.Padding(12); $logFrame.SurfaceColor=$uiSurfaceAlt
$logFrame.CornerRadius=16; $logFrame.Margin=New-Object Windows.Forms.Padding(0,6,0,0)
$log=New-Object Windows.Forms.TextBox
$log.Multiline=$true; $log.ReadOnly=$true; $log.ScrollBars='Vertical'; $log.BorderStyle='None'
$log.BackColor=$uiSurfaceAlt; $log.ForeColor=UiColor '#D5E5F5'; $log.Font=[EdgeRewards.UI.Typography]::Create(9.5,$false)
$log.Dock='Fill'; $log.Margin=New-Object Windows.Forms.Padding(0)
$log.Text='Nhật ký sẽ xuất hiện ở đây khi bạn bắt đầu.'
$logFrame.Controls.Add($log); UiRow $activityBody $logFrame
$overview.Add_Click({$content.AutoScrollPosition=New-Object Drawing.Point(0,0)})
$appearanceImage=$null
function Set-AppWallpaper([string]$path){
    $source=[Drawing.Image]::FromFile($path)
    try{
        $next=New-Object Drawing.Bitmap($source); $wallpaper.SetWallpaper($source)
        $previous=$script:appearanceImage; $hero.Image=$next; $script:appearanceImage=$next; $hero.Invalidate()
        if($previous){$previous.Dispose()}
    }finally{$source.Dispose()}
}
$appearanceConfig=Join-Path $root 'data\appearance.json'
$wallpaperPath=Join-Path $root 'assets\calm-lake.jpg'
if(Test-Path -LiteralPath $appearanceConfig){
    try{
        $savedAppearance=[IO.File]::ReadAllText($appearanceConfig)|ConvertFrom-Json
        $oldDefault=Join-Path $root 'assets\background.jpg'
        if($savedAppearance.wallpaper -and ($savedAppearance.theme -eq 'calm' -or $savedAppearance.wallpaper -ne $oldDefault) -and (Test-Path -LiteralPath $savedAppearance.wallpaper)){
            $wallpaperPath=$savedAppearance.wallpaper
        }
    }catch{}
}
if(Test-Path -LiteralPath $wallpaperPath){Set-AppWallpaper $wallpaperPath}
$changeWallpaper.Add_Click({
    $dialog=New-Object Windows.Forms.OpenFileDialog
    $dialog.Title='Chọn ảnh nền'; $dialog.Filter='Ảnh (*.jpg;*.jpeg;*.png;*.bmp)|*.jpg;*.jpeg;*.png;*.bmp'
    try{
        if($dialog.ShowDialog($form) -eq 'OK'){
            Set-AppWallpaper $dialog.FileName
            $null=New-Item -ItemType Directory -Path (Split-Path -Parent $appearanceConfig) -Force
            [IO.File]::WriteAllText($appearanceConfig,(@{wallpaper=$dialog.FileName;theme='calm'}|ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
        }
    }catch{[Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Không mở được ảnh nền')|Out-Null}
    finally{$dialog.Dispose()}
})
function Set-UiState([string]$state){
    switch($state){
        'running' {$caption='Đang chạy'; $foreground='#D6F2FF'; $surface='#2A5D83'; $border='#5997BA'}
        'waiting' {$caption='Cần thao tác'; $foreground='#FFE7AF'; $surface='#554D3E'; $border='#8D7B55'}
        'stopping' {$caption='Đang dừng'; $foreground='#C7D7EA'; $surface='#304461'; $border='#536D8C'}
        'stopped' {$caption='Đã dừng'; $foreground='#C7D7EA'; $surface='#304461'; $border='#536D8C'}
        'error' {$caption='Có lỗi'; $foreground='#FFD5DF'; $surface='#593F5B'; $border='#946C8D'}
        default {$caption='Sẵn sàng'; $foreground='#BFECDD'; $surface='#274F59'; $border='#4E7D80'}
    }
    $stateText.Text='●  '+$caption; $stateText.ForeColor=UiColor $foreground
    $statePanel.SurfaceColor=UiColor $surface; $statePanel.BorderColor=UiColor $border
    $statePanel.Invalidate($true)
}
Set-UiState 'idle'

# Settle layout first, then repaint all descendants. Each child background is
# positioned in the root wallpaper, so ancestor resizes change its pixels too.
$script:appearanceUpdating=$false
$script:appearanceColumns=2
function Update-AppAppearance {
    if($script:appearanceUpdating -or $form.IsDisposed -or $form.WindowState -eq 'Minimized'){return}
    $script:appearanceUpdating=$true
    try{
        $availableWidth=$content.ClientSize.Width-$content.Padding.Horizontal
        $fontScale=[Math]::Max(1,$autoStop.Font.Size/10)
        $columns=if($availableWidth -ge (780*$fontScale)){2}else{1}
        $workspace.SuspendLayout()
        try{
            if($columns -ne $script:appearanceColumns){
                $workspace.Controls.Remove($settings); $workspace.Controls.Remove($activity)
                $workspace.ColumnStyles.Clear(); $workspace.RowStyles.Clear()
                $workspace.ColumnCount=$columns; $workspace.RowCount=if($columns -eq 2){1}else{2}
                $null=$workspace.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
                $null=$workspace.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize',0)))
                if($columns -eq 2){
                    $null=$workspace.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
                    $workspace.Controls.Add($settings,0,0); $workspace.Controls.Add($activity,1,0)
                }else{
                    $null=$workspace.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize',0)))
                    $workspace.Controls.Add($settings,0,0); $workspace.Controls.Add($activity,0,1)
                }
                $script:appearanceColumns=$columns
            }
            if($columns -eq 2){
                $settings.Margin=New-Object Windows.Forms.Padding(0,0,16,0)
                $workspace.ColumnStyles[0].SizeType='Absolute'
                $targetWidth=[Math]::Min([int](440*$fontScale),[int]($availableWidth*.44))
                if($workspace.ColumnStyles[0].Width -ne $targetWidth){$workspace.ColumnStyles[0].Width=$targetWidth}
                $workspace.ColumnStyles[1].SizeType='Percent'; $workspace.ColumnStyles[1].Width=100
            }else{$settings.Margin=New-Object Windows.Forms.Padding(0,0,0,18)}
            $hero.PreferredHeight=[Math]::Min(260,[Math]::Max(190,[int](($content.ClientSize.Height-$content.Padding.Vertical)*.23)))
        }finally{$workspace.ResumeLayout($true)}
        $main.PerformLayout()
        $targetLogHeight=190
        if($columns -eq 2){
            $freeHeight=$content.ClientSize.Height-$content.Padding.Vertical-$workspace.Top-8
            $overhead=$activityBody.Height-$logFrame.Height+$activity.Padding.Vertical
            $targetLogHeight=[Math]::Max(190,$freeHeight-$overhead)
        }
        if($logFrame.Height -ne $targetLogHeight){$logFrame.Height=$targetLogHeight; $main.PerformLayout()}
        [EdgeRewards.UI.WindowTheme]::RefreshAppearance($form)
    }finally{$script:appearanceUpdating=$false}
}
$appearanceTimer=New-Object Windows.Forms.Timer
$appearanceTimer.Interval=40
$appearanceTimer.Add_Tick({$appearanceTimer.Stop(); Update-AppAppearance})
function Request-AppAppearance {
    if(-not $script:appearanceUpdating -and -not $form.IsDisposed){$appearanceTimer.Stop(); $appearanceTimer.Start()}
}
$form.Add_Shown({Update-AppAppearance})
$form.Add_Resize({Request-AppAppearance})
$content.Add_ClientSizeChanged({Request-AppAppearance})
$status.Add_TextChanged({Request-AppAppearance})
$autoStop.Add_CheckedChanged({Request-AppAppearance})
$form.Add_Disposed({$appearanceTimer.Stop(); $appearanceTimer.Dispose()})
