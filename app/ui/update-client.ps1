. (Join-Path $root 'scripts\update-core.ps1')
. (Join-Path $root 'scripts\update-source.ps1')
$script:updateState=@{Process=$null;ResultPath='';MetadataPath='';Available=$null;Manual=$false;Phase='check'}

function Show-AppUpdateMessage([string]$message,[switch]$Confirm){
    if($Confirm){return [Windows.Forms.MessageBox]::Show($form,$message,'Cập nhật app','YesNo','Information')}
    [Windows.Forms.MessageBox]::Show($form,$message,'Cập nhật')|Out-Null
}
function Clear-AppUpdateMetadata {
    $script:updateState.Available=$null
    $script:updateState.MetadataPath=''
}
function Restore-UpdateButtons {
    $checkUpdate.Enabled=$true
    if($script:updateState.Phase -eq 'download' -and (-not $script:process -or $script:process.HasExited)){
        $run.Enabled=$true; $login.Enabled=$true; $changeAccount.Enabled=$true
    }
}
function Show-UpdateInstallPrompt {
    if($script:process -and -not $script:process.HasExited){
        Show-AppUpdateMessage 'Dừng lượt chạy trước khi cập nhật app.'
        return
    }
    $release=$script:updateState.Available
    if(-not $release){return}
    $message='Có phiên bản '+$release.version+'.'+"`r`n`r`n"
    if($release.notes){$message+=$release.notes+"`r`n`r`n"}
    $message+='Cập nhật ngay? App sẽ đóng và mở lại; tài khoản và dữ liệu được giữ nguyên.'
    if((Show-AppUpdateMessage $message -Confirm) -eq 'Yes'){
        Start-UpdateJob 'download'
    }
}
function Start-UpdateJob([string]$phase='check',[bool]$manual=$false){
    if($script:updateState.Process){return}
    if($phase -notin @('check','download')){throw 'Invalid update phase.'}
    if($phase -eq 'download' -and $script:process -and -not $script:process.HasExited){
        Show-AppUpdateMessage 'Dừng lượt chạy trước khi cập nhật app.'
        return
    }
    $script:updateState.Phase=$phase; $script:updateState.Manual=$manual
    try{
        $resultDirectory=Join-Path $root 'data\updates'
        Assert-NoUpdateReparse $root $resultDirectory
        $null=New-Item -ItemType Directory -Path $resultDirectory -Force -ErrorAction Stop
        if(-not [IO.Directory]::Exists($resultDirectory)){throw 'Could not create update result folder.'}
        $script:updateState.ResultPath=Join-Path $resultDirectory ([Guid]::NewGuid().ToString('N')+'.json')
        $powershell=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $command=Join-Path $root 'scripts\check-update.ps1'
        $arguments='-NoProfile -ExecutionPolicy Bypass -File "{0}" -Root "{1}" -ResultPath "{2}"' -f $command,$root,$script:updateState.ResultPath
        if($phase -eq 'download'){
            $arguments+=' -Download -MetadataPath "'+$script:updateState.MetadataPath+'"'
            $run.Enabled=$false; $login.Enabled=$false; $changeAccount.Enabled=$false
            $versionLabel.Text='Đang tải và kiểm tra bản mới...'
        }
        $checkUpdate.Enabled=$false
        $checkUpdate.Text=if($phase -eq 'download'){'Đang tải cập nhật...'}else{'Đang kiểm tra...'}
        $script:updateState.Process=Start-UiWorkerProcess $powershell $arguments $root ($script:updateState.ResultPath+'.out.log') ($script:updateState.ResultPath+'.error.log')
    }catch{
        $script:updateState.Process=$null
        Clear-AppUpdateMetadata
        Restore-UpdateButtons
        $checkUpdate.Text='Kiểm tra cập nhật'
        $versionLabel.Text='Chưa kết nối được nguồn cập nhật'
        if($manual -or $phase -eq 'download'){
            Show-AppUpdateMessage 'Chưa mở được bước cập nhật. Hãy thử lại.'
        }
    }
}
function Start-AppUpdateCheck([bool]$manual=$false){
    if($script:updateState.Process){if($manual){$script:updateState.Manual=$true};return}
    if($manual -and $script:updateState.Available){Show-UpdateInstallPrompt;return}
    Start-UpdateJob 'check' $manual
}
function Start-StagedUpdateInstall([string]$stage){
    $stage=[IO.Path]::GetFullPath($stage)
    $prefix=[IO.Path]::GetFullPath((Join-Path $root '.updates'))+'\'
    if(-not $stage.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath (Join-Path $stage 'release.json'))){throw 'Invalid update stage.'}
    Assert-NoUpdateReparse $root $stage
    if($script:process -and -not $script:process.HasExited){throw 'A run started before installation.'}
    $helper=Join-Path (Split-Path -Parent $stage) 'helper'
    Assert-NoUpdateReparse $root $helper
    $null=New-Item -ItemType Directory -Path $helper -Force
    foreach($name in @('apply-update.ps1','update-core.ps1')){
        $destination=Join-Path $helper $name
        Assert-NoUpdateReparse $root $destination
        Copy-Item -LiteralPath (Join-Path $root ('scripts\'+$name)) -Destination $destination -Force -ErrorAction Stop
    }
    $powershell=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments='-NoProfile -ExecutionPolicy Bypass -File "{0}" -Root "{1}" -StageDirectory "{2}" -ParentProcessId {3}' -f (Join-Path $helper 'apply-update.ps1'),$root,$stage,$PID
    $helperProcess=Start-Process -FilePath $powershell -ArgumentList $arguments -WorkingDirectory $root -WindowStyle Hidden -PassThru
    $helperProcess.Dispose()
    $form.Close()
}
function Update-AppUpdateUi {
    $child=$script:updateState.Process
    if(-not $child -or -not $child.HasExited){return}
    $child.WaitForExit(); $child.Dispose(); $script:updateState.Process=$null
    $result=$null
    try{if(Test-Path -LiteralPath $script:updateState.ResultPath){$result=[IO.File]::ReadAllText($script:updateState.ResultPath)|ConvertFrom-Json}}catch{}
    Restore-UpdateButtons
    switch($result.status){
        'available' {
            $script:updateState.Available=$result.update
            $script:updateState.MetadataPath=$script:updateState.ResultPath
            $checkUpdate.Text='Cập nhật '+$result.update.version
            $versionLabel.Text='Đã có phiên bản mới'
            if($script:updateState.Manual){Show-UpdateInstallPrompt}
        }
        'current' {
            Clear-AppUpdateMetadata
            $checkUpdate.Text='Kiểm tra cập nhật'; $versionLabel.Text='Phiên bản '+$result.current_version
            if($script:updateState.Manual){Show-AppUpdateMessage 'Bạn đang dùng bản mới nhất.'}
        }
        'unconfigured' {
            Clear-AppUpdateMetadata
            $checkUpdate.Text='Kiểm tra cập nhật'
            $versionLabel.Text='Chưa thiết lập nguồn cập nhật'
            if($script:updateState.Manual){Show-AppUpdateMessage 'Người phát hành chưa thiết lập nguồn cập nhật cho bản app này.'}
        }
        'ready' {
            try{Start-StagedUpdateInstall $result.stage_directory}catch{
                $checkUpdate.Text='Thử cập nhật lại'; $versionLabel.Text='Chưa cài được bản cập nhật'
                Clear-AppUpdateMetadata
                Show-AppUpdateMessage 'Chưa cài được bản cập nhật. App hiện tại vẫn dùng được; hãy thử lại sau.'
            }
        }
        default {
            Clear-AppUpdateMetadata
            $checkUpdate.Text='Kiểm tra cập nhật'; $versionLabel.Text='Chưa kiểm tra được bản mới'
            if($script:updateState.Manual -or $script:updateState.Phase -eq 'download'){
                Show-AppUpdateMessage 'Không tải hoặc kiểm tra được bản cập nhật. Kiểm tra kết nối mạng rồi thử lại.'
            }
        }
    }
}
$updateTimer=New-Object Windows.Forms.Timer
$updateTimer.Interval=400
$updateTimer.Add_Tick({Update-AppUpdateUi})
$checkUpdate.Add_Click({Start-AppUpdateCheck $true})
$form.Add_Shown({
    try{
        $path=Join-Path $root 'config\updates.json'
        if(Test-Path -LiteralPath $path){
            $configuration=[IO.File]::ReadAllText($path)|ConvertFrom-Json
            if(Test-UpdateConfiguration $configuration){Start-AppUpdateCheck $false}
        }
    }catch{}
})
$form.Add_Disposed({
    $updateTimer.Stop(); $updateTimer.Dispose()
    if($script:updateState.Process){$script:updateState.Process.Dispose();$script:updateState.Process=$null}
})
$updateTimer.Start()
