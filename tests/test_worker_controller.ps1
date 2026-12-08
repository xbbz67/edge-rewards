$ErrorActionPreference='Stop'
$workspaceRoot=Split-Path -Parent $PSScriptRoot
. (Join-Path $workspaceRoot 'app\ui\log-reader.ps1')
$tokens=$null; $syntaxErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $workspaceRoot 'app\app.ps1'),[ref]$tokens,[ref]$syntaxErrors)
if($syntaxErrors){throw 'App has syntax errors.'}
$names=@('Restore-WorkerIdentityDisplay','Start-Worker','Update-WorkerUi')
foreach($definition in $ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $names},$true)){
    # Exercise the production functions without executing app startup or its real profile.
    Invoke-Expression $definition.Extent.Text
}
function Assert-Controller($condition,[string]$message){if(-not $condition){throw $message}}
function New-FakeLog {
    $result=[pscustomobject]@{Text='';SelectionStart=0}
    $result|Add-Member ScriptProperty TextLength {$this.Text.Length}
    $result|Add-Member ScriptMethod AppendText {param($value) $this.Text+=$value}
    $result|Add-Member ScriptMethod Clear {$this.Text=''}
    $result|Add-Member ScriptMethod ScrollToCaret {}
    return $result
}
function New-FakeWorker([bool]$exited,[int]$code){
    $result=[pscustomobject]@{HasExited=$exited;ExitCode=$code;Disposed=$false}
    $result|Add-Member ScriptMethod Dispose {$this.Disposed=$true}
    return $result
}
function Set-UiState([string]$value){$script:lastUiState=$value}
function Show-WorkerStartError([string]$message){$script:startErrors.Add($message)}
function Get-UiWorkerExitCode($child){return $child.ExitCode}
function Start-UiWorkerProcess { $script:startAttempts++; throw 'Fixture launch failure' }
function Update-AccountIdentityDisplay($identity=$null,[switch]$ReadSaved){
    if($ReadSaved){$script:cacheReads++;$identityStatus.Text='Saved identity'}
    else{
        $script:identityCalls.Add($identity)
        $identityStatus.Text=if($identity.status -eq 'verified'){'Fresh identity'}else{'Waiting identity'}
    }
}
$fixture=Join-Path $workspaceRoot ('data\worker-controller-test-'+[Guid]::NewGuid().ToString('N'))
$prefix=[IO.Path]::GetFullPath((Join-Path $workspaceRoot 'data'))+'\worker-controller-test-'
if(-not ([IO.Path]::GetFullPath($fixture)).StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid fixture path.'}
$null=New-Item -ItemType Directory -Path $fixture
function Reset-ControllerFixture {
    $script:root=$fixture; $script:accountData=$fixture; $script:runData=$fixture; $script:accountId='default'
    $script:logPath=Join-Path $fixture 'current.log'; [IO.File]::WriteAllText($script:logPath,'')
    $script:process=$null; $script:lineCount=0; $script:loginOnly=$true
    $script:identityConfirmedThisRun=$false; $script:identityEventThisRun=$null
    $script:accountChangePending=$false; $script:stopRequested=$false
    $script:cacheReads=0; $script:startAttempts=0
    $script:startErrors=New-Object 'Collections.Generic.List[string]'
    $script:identityCalls=New-Object 'Collections.Generic.List[object]'
    $script:run=[pscustomobject]@{Enabled=$false}; $script:login=[pscustomobject]@{Enabled=$false}
    $script:stop=[pscustomobject]@{Enabled=$true}; $script:resume=[pscustomobject]@{Enabled=$false}
    $script:changeAccount=[pscustomobject]@{Enabled=$true}
    $script:status=[pscustomobject]@{Text=''}; $script:identityStatus=[pscustomobject]@{Text='Đang xác nhận tài khoản trong Edge...'}
    $script:searches=[pscustomobject]@{Value=30}; $script:delay=[pscustomobject]@{Value=15}
    $script:autoStop=[pscustomobject]@{Checked=$true}; $script:log=New-FakeLog
}
function Write-ControllerEvent($identity,[bool]$waiting=$false){
    $event=@{message='Fixture event';waiting=$waiting}
    if($identity){$event.account_identity=$identity}
    [IO.File]::AppendAllText($script:logPath,($event|ConvertTo-Json -Compress)+"`n")
}
try{
    Reset-ControllerFixture
    $script:process=New-FakeWorker $true 0; $finished=$script:process
    $lock=[IO.File]::Open($script:logPath,'Open','ReadWrite','None')
    try{Update-WorkerUi}finally{$lock.Dispose()}
    Assert-Controller ($null -eq $script:process -and $finished.Disposed -and $run.Enabled -and $login.Enabled) 'Locked log prevented worker completion.'
    Assert-Controller ($identityStatus.Text -eq 'Saved identity' -and $script:cacheReads -eq 1) 'Locked log left an indefinite identity check.'

    foreach($exit in @(0,1)){
        Reset-ControllerFixture
        $script:process=New-FakeWorker $true $exit; $script:stopRequested=($exit -eq 0)
        Update-WorkerUi
        Assert-Controller ($identityStatus.Text -eq 'Saved identity' -and $run.Enabled) 'Stop/failure did not restore saved identity.'
        $expected=if($exit -eq 0){'stopped'}else{'error'}
        Assert-Controller ($script:lastUiState -eq $expected) 'Incorrect completion state.'
    }

    Reset-ControllerFixture
    $script:process=New-FakeWorker $true 0
    Write-ControllerEvent ([pscustomobject]@{profile_id='default';status='verified';email='fixture@example.org'})
    Update-WorkerUi
    Assert-Controller ($identityStatus.Text -eq 'Fresh identity' -and $script:cacheReads -eq 0) 'Fresh confirmed identity was downgraded to cache.'

    foreach($identityState in @('signed_out','unknown')){
        Reset-ControllerFixture
        $script:process=New-FakeWorker $true 1; $script:identityConfirmedThisRun=$true
        Write-ControllerEvent ([pscustomobject]@{profile_id='default';status=$identityState})
        Update-WorkerUi
        Assert-Controller ($script:cacheReads -eq 0 -and -not $script:identityConfirmedThisRun) 'Sign-out/unknown restored an old cached identity.'
        Assert-Controller ($identityStatus.Text -notlike 'Đang*' -and $identityStatus.Text -ne 'Waiting identity') 'Finished run still shows waiting for identity.'
    }

    Reset-ControllerFixture
    $script:process=New-FakeWorker $true 0
    Write-ControllerEvent ([pscustomobject]@{profile_id=('a'*32);status='verified';email='other@example.org'})
    Update-WorkerUi
    Assert-Controller ($script:identityCalls.Count -eq 0 -and $script:cacheReads -eq 1) 'Another profile confirmed the active identity.'

    Reset-ControllerFixture
    $script:identityConfirmedThisRun=$true
    $null=Start-Worker $true
    Assert-Controller ($script:startErrors.Count -eq 1 -and $script:lastUiState -eq 'error') 'Launch failure was not reported.'
    Assert-Controller ($identityStatus.Text -eq 'Saved identity' -and $run.Enabled -and $login.Enabled -and -not $stop.Enabled -and -not $resume.Enabled) 'Launch failure left stale controls/identity.'

    Reset-ControllerFixture
    $lock=[IO.File]::Open($script:logPath,'Open','ReadWrite','None')
    try{$null=Start-Worker $true}finally{$lock.Dispose()}
    Assert-Controller ($script:startErrors.Count -eq 1 -and $script:startAttempts -eq 0 -and $identityStatus.Text -eq 'Saved identity') 'Pre-launch file failure escaped recovery.'

    Reset-ControllerFixture
    $script:process=New-FakeWorker $false 0
    Write-ControllerEvent $null $true; Update-WorkerUi
    Assert-Controller ($resume.Enabled -and $script:lastUiState -eq 'waiting') 'Waiting state was lost.'
    Write-ControllerEvent $null $false; Update-WorkerUi
    Assert-Controller (-not $resume.Enabled -and $script:lastUiState -eq 'running') 'Resume remained enabled after waiting ended.'
    $script:process.HasExited=$true; Update-WorkerUi
    Assert-Controller ($run.Enabled -and -not $resume.Enabled) 'Completion did not reset waiting controls.'
    Write-Output 'Worker controller: log lock, exit/stop, fresh/cached/unknown identity, profile isolation, start failure and waiting state passed.'
}finally{
    $resolved=[IO.Path]::GetFullPath($fixture)
    if(-not $resolved.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe fixture cleanup.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
