$ErrorActionPreference='Stop'
$workspaceRoot=Split-Path -Parent $PSScriptRoot
. (Join-Path $workspaceRoot 'scripts\update-core.ps1')
$tokens=$null;$syntaxErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $workspaceRoot 'app\ui\update-client.ps1'),[ref]$tokens,[ref]$syntaxErrors)
if($syntaxErrors){throw 'Updater client has syntax errors.'}
foreach($definition in $ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst]},$true)){
    Invoke-Expression $definition.Extent.Text
}
$realInstall=${function:Start-StagedUpdateInstall}
function Assert-Client($condition,[string]$message){if(-not $condition){throw $message}}
function New-FakeUpdateWorker([bool]$exited=$true){
    $child=[pscustomobject]@{HasExited=$exited;Disposed=$false;Waited=$false}
    $child|Add-Member ScriptMethod WaitForExit {$this.Waited=$true}
    $child|Add-Member ScriptMethod Dispose {$this.Disposed=$true}
    return $child
}
function Show-AppUpdateMessage([string]$message,[switch]$Confirm){
    $script:messages.Add($message)
    if($Confirm){return $script:confirmation}
}
function Start-UiWorkerProcess {
    $script:startCalls++
    if($script:failStart){throw 'Fixture process start failure.'}
    return New-FakeUpdateWorker $false
}
function Start-StagedUpdateInstall([string]$stage){
    $script:installCalls.Add($stage)
    if($script:failInstall){throw 'Fixture install failure.'}
}
$fixture=Join-Path $workspaceRoot ('data\update-client-test-'+[Guid]::NewGuid().ToString('N'))
$allowed=[IO.Path]::GetFullPath((Join-Path $workspaceRoot 'data'))+'\update-client-test-'
$null=New-Item -ItemType Directory -Path $fixture
function Reset-UpdateClientFixture {
    $script:root=$fixture
    $script:process=$null
    $script:updateState=@{Process=$null;ResultPath=(Join-Path $fixture ([Guid]::NewGuid().ToString('N')+'.json'));MetadataPath='stale.json';Available=[pscustomobject]@{version='1.0.1';notes='Fixture'};Manual=$false;Phase='check'}
    $script:checkUpdate=[pscustomobject]@{Enabled=$false;Text='Checking'}
    $script:versionLabel=[pscustomobject]@{Text='Available'}
    $script:run=[pscustomobject]@{Enabled=$false};$script:login=[pscustomobject]@{Enabled=$false};$script:changeAccount=[pscustomobject]@{Enabled=$false}
    $script:messages=New-Object 'Collections.Generic.List[string]'
    $script:installCalls=New-Object 'Collections.Generic.List[string]'
    $script:confirmation='No';$script:startCalls=0;$script:failStart=$false;$script:failInstall=$false
}
function Complete-UpdateJob($result){
    [IO.File]::WriteAllText($script:updateState.ResultPath,($result|ConvertTo-Json -Depth 5),(New-Object Text.UTF8Encoding($true)))
    $script:updateState.Process=New-FakeUpdateWorker
    return $script:updateState.Process
}
try{
    Reset-UpdateClientFixture
    $script:updateState.Process=New-FakeUpdateWorker $false
    $pending=$script:updateState.Process
    Update-AppUpdateUi
    Assert-Client (-not $pending.Disposed -and -not $checkUpdate.Enabled) 'Pending updater changed controls or disposed its child.'
    Start-AppUpdateCheck $true
    Assert-Client ($script:updateState.Manual -and $script:startCalls -eq 0) 'Manual check started a second pending updater.'

    Reset-UpdateClientFixture
    $child=Complete-UpdateJob @{status='available';update=@{version='1.2.3';notes='Release notes'}}
    Update-AppUpdateUi
    Assert-Client ($child.Waited -and $child.Disposed -and $null -eq $script:updateState.Process -and $checkUpdate.Enabled) 'Updater completion did not release process or restore button.'
    Assert-Client ($script:updateState.Available.version -eq '1.2.3' -and $script:updateState.MetadataPath -eq $script:updateState.ResultPath) 'Available update metadata was not saved.'
    Assert-Client ($checkUpdate.Text -eq 'Cập nhật 1.2.3' -and $messages.Count -eq 0) 'Background check prompted or lost available version.'

    foreach($state in @('current','unconfigured','error')){
        Reset-UpdateClientFixture
        $script:updateState.Phase='download'
        $child=Complete-UpdateJob @{status=$state;current_version='1.0.0'}
        Update-AppUpdateUi
        Assert-Client ($null -eq $script:updateState.Available -and -not $script:updateState.MetadataPath) ('Stale metadata survived '+$state+'.')
        Assert-Client ($run.Enabled -and $login.Enabled -and $changeAccount.Enabled -and $checkUpdate.Enabled) ('Controls were not restored after '+$state+'.')
    }

    Reset-UpdateClientFixture
    $script:updateState.Phase='download';$script:process=New-FakeUpdateWorker $false
    $null=Complete-UpdateJob @{status='error'}
    Update-AppUpdateUi
    Assert-Client (-not $run.Enabled -and -not $login.Enabled -and -not $changeAccount.Enabled) 'Failed updater enabled controls while worker was active.'

    Reset-UpdateClientFixture
    $script:updateState.Process=New-FakeUpdateWorker
    [IO.File]::WriteAllText($script:updateState.ResultPath,'broken-json')
    Update-AppUpdateUi
    Assert-Client ($checkUpdate.Enabled -and $null -eq $script:updateState.Available) 'Invalid result left updater stuck or cached.'

    Reset-UpdateClientFixture
    $script:updateState.Phase='download';$script:failInstall=$true
    $null=Complete-UpdateJob @{status='ready';stage_directory='fixture-stage'}
    Update-AppUpdateUi
    Assert-Client ($installCalls.Count -eq 1 -and $run.Enabled -and $messages.Count -eq 1 -and $null -eq $script:updateState.Available) 'Failed install did not preserve a usable app with an error message.'

    Reset-UpdateClientFixture
    $script:process=New-FakeUpdateWorker $false
    Show-UpdateInstallPrompt
    Start-UpdateJob 'download'
    Assert-Client ($startCalls -eq 0 -and $messages.Count -eq 2) 'Updater started while a worker was active.'

    Reset-UpdateClientFixture
    Show-UpdateInstallPrompt
    Assert-Client ($startCalls -eq 0) 'Declining update still downloaded.'
    $script:confirmation='Yes'
    Show-UpdateInstallPrompt
    Assert-Client ($startCalls -eq 1 -and -not $run.Enabled -and -not $login.Enabled -and -not $changeAccount.Enabled -and -not $checkUpdate.Enabled) 'Confirmed update did not reserve the app while downloading.'
    $script:updateState.Process.Dispose();$script:updateState.Process=$null

    Reset-UpdateClientFixture
    $script:failStart=$true
    Start-UpdateJob 'download'
    Assert-Client ($run.Enabled -and $login.Enabled -and $changeAccount.Enabled -and $checkUpdate.Enabled -and $null -eq $script:updateState.Process -and $messages.Count -eq 1) 'Process launch failure left the app locked.'

    Reset-UpdateClientFixture
    $block=Join-Path $fixture 'not-a-folder';[IO.File]::WriteAllText($block,'fixture')
    $script:root=$block
    Start-UpdateJob 'download'
    Assert-Client ($run.Enabled -and $checkUpdate.Enabled -and $startCalls -eq 0 -and $messages.Count -eq 1) 'Filesystem setup failure escaped updater recovery.'

    Reset-UpdateClientFixture
    $stage=Join-Path $fixture '.updates\job-fixture\payload'
    $null=New-Item -ItemType Directory -Path $stage -Force
    [IO.File]::WriteAllText((Join-Path $stage 'release.json'),'{}')
    $script:process=New-FakeUpdateWorker $false
    $blocked=$false;try{& $realInstall $stage}catch{$blocked=$true}
    Assert-Client ($blocked -and -not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $stage) 'helper'))) 'Install copied helpers while a worker was active.'
    $script:process=$null
    $blocked=$false;try{& $realInstall $fixture}catch{$blocked=$true}
    Assert-Client $blocked 'Install accepted a stage outside .updates.'

    Write-Output 'Updater client: pending/completed jobs, metadata reset, worker exclusion, confirmation, failed result/install/launch/filesystem and control restoration passed.'
}finally{
    $resolved=[IO.Path]::GetFullPath($fixture)
    if(-not $resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe fixture cleanup.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
