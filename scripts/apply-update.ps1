param([Parameter(Mandatory=$true)][string]$Root,
      [Parameter(Mandatory=$true)][string]$StageDirectory,
      [Parameter(Mandatory=$true)][int]$ParentProcessId,
      [switch]$NoRestart,[switch]$NonInteractive)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'update-core.ps1')
$rootPath=[IO.Path]::GetFullPath($Root).TrimEnd('\')
$stagePath=[IO.Path]::GetFullPath($StageDirectory)
$dataPath=Join-Path $rootPath 'data'
$logPath=Join-Path $dataPath 'update-install.log'
$locks=New-Object 'Collections.Generic.List[object]'
$installAttempted=$false;$installed=$false;$originalVersion=$null
function Write-UpdateInstallLog([string]$Message){
    try{if([IO.Directory]::Exists($dataPath)){[IO.File]::AppendAllText($logPath,((Get-Date -Format s)+' '+$Message+"`r`n"),[Text.Encoding]::UTF8)}}catch{}
}
function Release-UpdateLocks {
    foreach($mutex in $locks){try{$mutex.ReleaseMutex()}catch{};$mutex.Dispose()};$locks.Clear()
}
try{
    if($ParentProcessId -le 0 -or $ParentProcessId -eq $PID){throw 'Invalid updater parent process.'}
    if(-not [IO.File]::Exists((Join-Path $rootPath 'app\app.ps1')) -or -not [IO.File]::Exists((Join-Path $rootPath 'Edge Rewards.exe'))){throw 'Invalid update app folder.'}
    Assert-NoUpdateReparse $rootPath $dataPath
    $null=New-Item -ItemType Directory -Path $dataPath -Force
    $parent=Get-Process -Id $ParentProcessId -ErrorAction SilentlyContinue
    if($parent){try{if(-not $parent.WaitForExit(60000)){throw 'App did not close; update cancelled.'}}finally{$parent.Dispose()}}
    $hash=[Security.Cryptography.SHA256]::Create()
    try{$key=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($rootPath.ToLowerInvariant()))).Replace('-','')}
    finally{$hash.Dispose()}
    foreach($prefix in @('EdgeRewardsLauncher_','EdgeRewards_')){
        $created=$false
        $mutex=New-Object Threading.Mutex($true,('Local\'+$prefix+$key),[ref]$created)
        if(-not $created){$mutex.Dispose();throw 'Another app instance is open; update cancelled.'}
        $locks.Add($mutex)
    }
    $originalVersion=Get-AppVersion $rootPath
    $installAttempted=$true
    $result=Install-StagedUpdate $rootPath $stagePath
    $installed=$true
    Write-UpdateInstallLog ('Updated to '+$result.Version)
    Release-UpdateLocks
    if(-not $NoRestart){Start-Process -FilePath (Join-Path $rootPath 'Edge Rewards.exe') -WorkingDirectory $rootPath -WindowStyle Hidden}
    Write-Output ('Update installed: '+$result.Version)
}catch{
    $message=$_.Exception.Message
    Write-UpdateInstallLog ('Update failed: '+$message)
    $oldAppSafe=$false
    if($installAttempted -and -not $installed -and $message -notlike '*rollback needs recovery*'){
        try{$oldAppSafe=(Get-AppVersion $rootPath) -eq $originalVersion}catch{}
    }
    Release-UpdateLocks
    if($oldAppSafe -and -not $NoRestart){
        try{Start-Process -FilePath (Join-Path $rootPath 'Edge Rewards.exe') -WorkingDirectory $rootPath -WindowStyle Hidden}catch{Write-UpdateInstallLog 'Could not reopen the previous app.'}
    }
    if(-not $NonInteractive){
        Add-Type -AssemblyName System.Windows.Forms
        $summary=if($installed){'Đã cập nhật, nhưng chưa mở lại được app. Hãy mở Edge Rewards.exe.'}elseif($oldAppSafe){'Chưa cập nhật được. Các tệp của bản trước đã được giữ lại.'}else{'Chưa cập nhật được. Xem data\update-install.log để biết chi tiết khôi phục.'}
        [Windows.Forms.MessageBox]::Show($summary,'Cập nhật Edge Rewards','OK','Error')|Out-Null
    }else{Write-Output ('Update failed: '+$message)}
    exit 1
}finally{
    Release-UpdateLocks
}
