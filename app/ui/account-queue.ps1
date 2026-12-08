# Run one worker at a time. Every account keeps its own browser/profile directory.
$script:accountQueue=$null

function Set-QueueControls([bool]$running) {
    $runAllAccounts.Enabled=-not $running
    $autoStop.Enabled=-not $running
    $delay.Enabled=-not $running
    $searches.Enabled=(-not $running) -and $autoStop.Checked
}

function Stop-AccountQueue {
    if($script:accountQueue -and $script:accountQueue.Active){
        $script:accountQueue.CancelRequested=$true
    }
}

function Save-AccountQueueReport {
    $queue=$script:accountQueue
    $document=[pscustomobject]@{
        started=$queue.Started;finished=(Get-Date -Format s);cancelled=$queue.CancelRequested
        total=$queue.Accounts.Count;checked=$queue.Results.Count
        results=@($queue.Results.ToArray())
        not_started=@($queue.Accounts | Select-Object -Skip $queue.NextIndex)
    }
    [IO.File]::WriteAllText($queue.ReportPath,($document|ConvertTo-Json -Depth 6),(New-Object Text.UTF8Encoding($false)))
}

function Finish-AccountQueue {
    $queue=$script:accountQueue
    $queue.Active=$false
    Set-QueueControls $false
    $errors=@($queue.Results | Where-Object {$_.status -eq 'error'}).Count
    $summary=if($queue.CancelRequested){
        'Đã dừng danh sách: đã chạy '+$queue.Results.Count+'/'+$queue.Accounts.Count+' tài khoản.'
    }else{
        'Đã chạy hết '+$queue.Accounts.Count+' tài khoản; '+$errors+' tài khoản gặp lỗi. Tự dừng.'
    }
    $queueProgress.Text=$summary
    $status.Text=$summary
    $log.AppendText("`r`n"+$summary+"`r`n")
    foreach($result in $queue.Results){
        $label=if($result.status -eq 'finished'){'Đã kiểm tra'}elseif($result.status -eq 'stopped'){'Đã dừng'}else{'Có lỗi'}
        $log.AppendText($result.name+': '+$label+"`r`n")
    }
    try{Save-AccountQueueReport}catch{
        $log.AppendText('Chưa lưu được báo cáo tổng hợp. Báo cáo từng tài khoản vẫn ở thư mục riêng.'+"`r`n")
    }
    Set-UiState $(if($errors -and -not $queue.CancelRequested){'error'}else{'stopped'})
}

function Add-AccountQueueResult([int]$exitCode,[bool]$stopped=$false,[string]$errorMessage='') {
    $queue=$script:accountQueue
    $item=$queue.Accounts[$queue.NextIndex-1]
    $queue.Results.Add([pscustomobject]@{
        id=$item.id;name=$item.name
        status=$(if($stopped){'stopped'}elseif($exitCode -eq 0){'finished'}else{'error'})
        exit_code=$exitCode;error=$errorMessage
    })
}

function Start-NextQueuedAccount {
    $queue=$script:accountQueue
    while($queue.Active -and -not $queue.CancelRequested -and $queue.NextIndex -lt $queue.Accounts.Count){
        $item=$queue.Accounts[$queue.NextIndex]
        $queue.NextIndex++
        try{
            $directory=Get-AccountDirectory $item.id
            $document=$script:accounts|ConvertTo-Json -Depth 5|ConvertFrom-Json
            $document.active=$item.id
            Save-Accounts $document
            $script:accounts=$document
            $script:accountId=$item.id; $script:accountData=$directory; $script:runData=$directory
            $script:identityConfirmedThisRun=$false; $script:identityEventThisRun=$null
            Update-AccountIdentityDisplay -ReadSaved
            $queueProgress.Text='Tài khoản '+$queue.NextIndex+'/'+$queue.Accounts.Count+': '+$item.name
            if(Start-Worker $false){return}
            Add-AccountQueueResult 1 $false 'Không mở được tiến trình chạy.'
        }catch{
            Add-AccountQueueResult 1 $false $_.Exception.Message
        }
    }
    Finish-AccountQueue
}

function Complete-QueuedAccount([int]$exitCode) {
    $queue=$script:accountQueue
    Add-AccountQueueResult $exitCode ($queue.CancelRequested -or $script:stopRequested)
    if($script:stopRequested){$queue.CancelRequested=$true}
    Start-NextQueuedAccount
}

function Start-AccountQueue {
    if(($script:process -and -not $script:process.HasExited) -or ($script:accountQueue -and $script:accountQueue.Active)){return}
    $snapshot=@($script:accounts.accounts | ForEach-Object {[pscustomobject]@{id=$_.id;name=$_.name}})
    if(-not $snapshot.Count){return}
    $script:accountQueue=@{
        Active=$true;CancelRequested=$false;Started=(Get-Date -Format s)
        Accounts=$snapshot;NextIndex=0;Results=(New-Object 'Collections.Generic.List[object]')
        Settings=@{Searches=[int]$searches.Value;Delay=[int]$delay.Value;ContinueSearches=$autoStop.Checked}
        ReportPath=(Join-Path $data ('batch-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N')+'.json'))
    }
    Set-QueueControls $true
    Start-NextQueuedAccount
    if(-not $script:accountQueue.Active){
        $run.Enabled=$true; $login.Enabled=$true; $stop.Enabled=$false; $resume.Enabled=$false; $changeAccount.Enabled=$true
    }
}

function Start-RequestedRun {
    if($runAllAccounts.Checked){Start-AccountQueue}else{Start-Worker $false | Out-Null}
}
