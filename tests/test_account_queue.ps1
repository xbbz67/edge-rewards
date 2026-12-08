$ErrorActionPreference='Stop'
$workspace=Split-Path -Parent $PSScriptRoot
. (Join-Path $workspace 'app\accounts.ps1')
. (Join-Path $workspace 'app\ui\log-reader.ps1')
. (Join-Path $workspace 'app\ui\account-queue.ps1')
$originalSave=${function:Save-Accounts}
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $workspace 'app\app.ps1'),[ref]$tokens,[ref]$errors)
if($errors){throw ($errors|Out-String)}
$names=@('Start-Worker','Update-WorkerUi','Restore-WorkerIdentityDisplay')
foreach($definition in $ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $names},$true)){
    Invoke-Expression $definition.Extent.Text
}
$fixture=Join-Path $workspace ('data\account-queue-test-'+[Guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $fixture
function Assert-Queue($condition,[string]$message){if(-not $condition){throw $message}}
function Save-Accounts($document){
    if($script:failSave.Contains([string]$document.active)){throw 'Fixture selection save failure'}
    & $originalSave $document
}
function New-FakeQueueWorker {
    $child=[pscustomobject]@{HasExited=$false;ExitCode=0;Disposed=$false}
    $child|Add-Member ScriptMethod Dispose {$this.Disposed=$true}
    return $child
}
function Start-UiWorkerProcess($python,$arguments,$directory,$outputPath,$errorPath){
    $script:attempts.Add($script:accountId)
    if($script:failStart.Contains([string]$script:accountId)){throw 'Fixture process launch failure'}
    $child=New-FakeQueueWorker
    $script:launches.Add([pscustomobject]@{id=$script:accountId;arguments=$arguments;output=$outputPath;error=$errorPath;child=$child})
    return $child
}
function Get-UiWorkerExitCode($child){return $child.ExitCode}
function Set-UiState($state){$script:lastState=$state}
function Show-WorkerStartError($message){$script:modalErrors.Add($message)}
function Show-AccountPicker {$script:pickerShown++}
function Update-AccountIdentityDisplay($identity=$null,[switch]$ReadSaved){$identityStatus.Text='Fixture identity '+$script:accountId}
function Reset-QueueFixture {
    $script:root=Join-Path $fixture ([Guid]::NewGuid().ToString('N'))
    $script:data=Join-Path $root 'data';$null=New-Item -ItemType Directory -Path $data -Force
    $script:accounts=[pscustomobject]@{schema_version=1;active=('b'*32);accounts=@(
        [pscustomobject]@{id='default';name='Cá nhân'},
        [pscustomobject]@{id=('a'*32);name='Học tập'},
        [pscustomobject]@{id=('b'*32);name='Công việc'}
    )}
    $script:failSave=New-Object 'Collections.Generic.HashSet[string]'
    $script:failStart=New-Object 'Collections.Generic.HashSet[string]'
    $script:launches=New-Object 'Collections.Generic.List[object]'
    $script:attempts=New-Object 'Collections.Generic.List[string]'
    $script:modalErrors=New-Object 'Collections.Generic.List[string]'
    Save-Accounts $script:accounts
    foreach($item in $script:accounts.accounts){
        $directory=Get-AccountDirectory $item.id
        $null=New-Item -ItemType Directory -Path (Join-Path $directory 'edge-profile') -Force
        [IO.File]::WriteAllText((Join-Path $directory 'edge-profile\session-marker'),('session-'+$item.id))
    }
    $script:accountId=$script:accounts.active; $script:accountData=Get-AccountDirectory $script:accountId
    $script:runData=$script:accountData; $script:logPath=Join-Path $script:accountData 'current.log'
    $script:accountQueue=$null; $script:process=$null; $script:lineCount=0
    $script:identityConfirmedThisRun=$false; $script:identityEventThisRun=$null
    $script:stopRequested=$false; $script:accountChangePending=$false; $script:loginOnly=$false; $script:pickerShown=0
    foreach($name in @('run','login','stop','resume','changeAccount')){Set-Variable -Name $name -Scope Script -Value ([pscustomobject]@{Enabled=($name -notin @('stop','resume'))})}
    $script:runAllAccounts=[pscustomobject]@{Checked=$true;Enabled=$true}
    $script:autoStop=[pscustomobject]@{Checked=$true;Enabled=$true}
    $script:searches=[pscustomobject]@{Value=30;Enabled=$true};$script:delay=[pscustomobject]@{Value=15;Enabled=$true}
    $script:queueProgress=[pscustomobject]@{Text=''};$script:status=[pscustomobject]@{Text=''};$script:identityStatus=[pscustomobject]@{Text=''}
    $script:log=[pscustomobject]@{Text='';SelectionStart=0}
    $log|Add-Member ScriptProperty TextLength {$this.Text.Length}
    $log|Add-Member ScriptMethod Clear {$this.Text=''}
    $log|Add-Member ScriptMethod AppendText {param($message) $this.Text+=$message}
    $log|Add-Member ScriptMethod ScrollToCaret {}
}
function End-FakeQueueWorker([int]$exitCode=0){
    $child=$script:process; $child.HasExited=$true; $child.ExitCode=$exitCode
    Update-WorkerUi
    Assert-Queue $child.Disposed 'Finished child was not disposed before switching profiles.'
}
function Assert-SessionsPreserved {
    foreach($item in $script:accounts.accounts){
        $marker=Join-Path (Get-AccountDirectory $item.id) 'edge-profile\session-marker'
        Assert-Queue ([IO.File]::ReadAllText($marker) -ceq ('session-'+$item.id)) 'Batch changed session/profile data.'
    }
}
try{
    Reset-QueueFixture
    Start-RequestedRun
    Assert-Queue ($launches.Count -eq 1 -and $accountId -ceq 'default' -and $accountQueue.Active) 'Batch did not start at the first registry account.'
    Assert-Queue (-not $runAllAccounts.Enabled -and -not $delay.Enabled -and -not $autoStop.Enabled -and -not $run.Enabled) 'Batch settings were not reserved.'
    Start-RequestedRun
    Assert-Queue ($launches.Count -eq 1) 'Repeated start launched a second worker.'
    # Even programmatic changes to disabled fields cannot change a queued run's settings.
    $searches.Value=51;$delay.Value=120;$autoStop.Checked=$false
    $lock=[IO.File]::Open($script:logPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try{End-FakeQueueWorker}finally{$lock.Dispose()}
    Assert-Queue ($launches.Count -eq 2 -and $accountId -ceq ('a'*32) -and $queueProgress.Text -like '*2/3*') 'Locked log prevented sequential account transition.'
    Assert-Queue ($launches[1].arguments -like '*--searches 30 --delay 15*--continue-searches*') 'Queued run did not keep the initial settings.'
    Assert-Queue ($launches[1].output -eq (Join-Path (Get-AccountDirectory ('a'*32)) 'current.log')) 'Second account output went to another account.'
    End-FakeQueueWorker 1
    Assert-Queue ($launches.Count -eq 3 -and $accountId -ceq ('b'*32)) 'A worker error prevented later accounts from running.'
    End-FakeQueueWorker
    Assert-Queue (-not $accountQueue.Active -and $accountQueue.Results.Count -eq 3 -and $run.Enabled -and -not $stop.Enabled -and $runAllAccounts.Enabled) 'Batch did not stop and restore controls after all accounts.'
    Assert-Queue (($accountQueue.Results.status -join ',') -eq 'finished,error,finished') 'Batch results hid a failed account.'
    $report=[IO.File]::ReadAllText($accountQueue.ReportPath)|ConvertFrom-Json
    Assert-Queue ($report.total -eq 3 -and $report.checked -eq 3 -and @($report.not_started).Count -eq 0 -and -not $report.cancelled) 'Batch report is incomplete.'
    foreach($launch in $launches){Assert-Queue ($launch.arguments -notmatch '--login|--switch-account') 'Batch requested fresh login instead of a saved session.'}
    Assert-SessionsPreserved

    Reset-QueueFixture;Start-RequestedRun
    Stop-AccountQueue;$script:stopRequested=$true
    End-FakeQueueWorker
    $report=[IO.File]::ReadAllText($accountQueue.ReportPath)|ConvertFrom-Json
    Assert-Queue (-not $accountQueue.Active -and $launches.Count -eq 1 -and $report.cancelled -and @($report.not_started).Count -eq 2 -and $report.results[0].status -eq 'stopped') 'Stop advanced to the next account or lost cancellation.'

    Reset-QueueFixture;Start-RequestedRun
    Stop-AccountQueue;$script:stopRequested=$true;$script:accountChangePending=$true
    End-FakeQueueWorker
    Assert-Queue ($launches.Count -eq 1 -and $pickerShown -eq 1 -and -not $accountQueue.Active) 'Manual account change did not cancel the queue before opening the picker.'

    Reset-QueueFixture
    foreach($item in $accounts.accounts){$null=$failStart.Add($item.id)}
    Start-RequestedRun
    Assert-Queue ($attempts.Count -eq 3 -and $launches.Count -eq 0 -and -not $accountQueue.Active -and $accountQueue.Results.Count -eq 3 -and $run.Enabled -and $modalErrors.Count -eq 0) 'Launch failures blocked the queue or left controls stuck.'

    Reset-QueueFixture;$null=$failSave.Add('default')
    Start-RequestedRun
    Assert-Queue ($launches.Count -eq 1 -and $accountId -ceq ('a'*32) -and $accountQueue.Results[0].status -eq 'error') 'Failed account-selection write started the wrong profile or blocked the next one.'
    End-FakeQueueWorker;End-FakeQueueWorker
    Assert-SessionsPreserved

    Reset-QueueFixture;$runAllAccounts.Checked=$false
    Start-RequestedRun;End-FakeQueueWorker
    Assert-Queue ($launches.Count -eq 1 -and $launches[0].id -ceq ('b'*32) -and $null -eq $accountQueue) 'Single-account mode launched the account list.'

    Reset-QueueFixture
    $null=Start-Worker $true
    End-FakeQueueWorker
    Assert-Queue ($launches.Count -eq 1 -and $launches[0].arguments -match '--login' -and $null -eq $accountQueue) 'Login-only started a batch.'

    # Exercise actual process handles, output redirection and profile transitions without Edge.
    Reset-QueueFixture
    . (Join-Path $workspace 'app\ui\worker-process.ps1')
    $null=New-Item -ItemType Directory -Path (Join-Path $root '.runtime')
    Add-Type -OutputAssembly (Join-Path $root '.runtime\python.exe') -OutputType ConsoleApplication -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.Threading;
public static class AccountQueueFixture {
    public static int Main(string[] args) {
        Console.OutputEncoding = new UTF8Encoding(false);
        int position = Array.IndexOf(args, "--account");
        if(position < 0 || position + 1 >= args.Length) return 8;
        string id = args[position + 1];
        string data = Path.Combine(Environment.CurrentDirectory, "data");
        string profile = id == "default" ? data : Path.Combine(data, "accounts", id);
        using(var guard = new FileStream(Path.Combine(data, "queue-guard.lock"), FileMode.OpenOrCreate, FileAccess.Write, FileShare.None)) {
            File.AppendAllText(Path.Combine(data, "trace.txt"), "START " + id + "\n");
            Console.WriteLine("{\"message\":\"Isolated worker fixture\"}");
            for(int i = 0; i < 5; i++) {
                Thread.Sleep(50);
                if(File.Exists(Path.Combine(profile, "stop"))) break;
            }
            File.AppendAllText(Path.Combine(data, "trace.txt"), "END " + id + "\n");
        }
        return id == new String('a', 32) ? 7 : 0;
    }
}
'@
    Start-RequestedRun
    $deadline=[DateTime]::UtcNow.AddSeconds(15)
    while($accountQueue.Active -and [DateTime]::UtcNow -lt $deadline){Update-WorkerUi;Start-Sleep -Milliseconds 25}
    Assert-Queue (-not $accountQueue.Active -and $null -eq $script:process) 'Real worker queue did not finish.'
    $trace=[IO.File]::ReadAllLines((Join-Path $data 'trace.txt'))
    $expected=@('START default','END default',('START '+('a'*32)),('END '+('a'*32)),('START '+('b'*32)),('END '+('b'*32)))
    Assert-Queue (($trace -join '|') -ceq ($expected -join '|')) 'Real workers overlapped or used incorrect account paths/order.'
    Assert-Queue (($accountQueue.Results.status -join ',') -eq 'finished,error,finished') 'Real worker exit codes did not reach the batch report.'
    Assert-SessionsPreserved
    Write-Output 'Account queue: sequential profile isolation, saved-session flags, frozen settings, errors, locked log, stop/account-change cancellation, reports, launch/save failures, single-account and login-only modes passed.'
    Write-Output 'Real process integration: three isolated workers ran in order, exited before the next started, and preserved sessions. No Edge, login or reward actions were used.'
}finally{
    if($script:process -is [Diagnostics.Process]){
        try{if(-not $script:process.HasExited){$script:process.Kill();$null=$script:process.WaitForExit(5000)}}finally{$script:process.Dispose()}
    }
    $resolved=[IO.Path]::GetFullPath($fixture);$allowed=[IO.Path]::GetFullPath((Join-Path $workspace 'data'))+'\account-queue-test-'
    if(-not $resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe account queue cleanup.'}
    if(Test-Path -LiteralPath $resolved){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
