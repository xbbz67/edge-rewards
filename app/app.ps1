param([switch]$SmokeTest, [string]$PreviewPath)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$root = Split-Path -Parent $PSScriptRoot
$hash = [Security.Cryptography.SHA256]::Create()
$key = [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant()))).Replace('-', '')
$hash.Dispose()
$created = $false
$mutex = New-Object System.Threading.Mutex($true, "Local\EdgeRewards_$key", [ref]$created)
if (-not $created) {
    [System.Windows.Forms.MessageBox]::Show('App đang chạy. Hãy dùng cửa sổ đã mở.', 'Edge Rewards') | Out-Null
    $mutex.Dispose()
    exit
}
$data = Join-Path $root 'data'
New-Item -ItemType Directory -Path $data -Force | Out-Null
. (Join-Path $PSScriptRoot 'accounts.ps1')
try { Initialize-Accounts } catch {
    [Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Không đọc được danh sách tài khoản') | Out-Null
    $mutex.ReleaseMutex()
    $mutex.Dispose()
    exit 1
}
$script:accountChangePending = $false
$script:process = $null
$script:lineCount = 0
$script:logPath = Join-Path $data 'current.log'
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Edge Rewards Runner'
$windowIcon = $null
$iconPath = Join-Path $root 'assets\app.ico'
if (Test-Path -LiteralPath $iconPath) {
    $windowIcon = New-Object Drawing.Icon($iconPath)
    $form.Icon = $windowIcon
}
. (Join-Path $PSScriptRoot 'ui\layout.ps1')
. (Join-Path $PSScriptRoot 'ui\log-reader.ps1')
. (Join-Path $PSScriptRoot 'ui\worker-process.ps1')
. (Join-Path $PSScriptRoot 'ui\account-queue.ps1')
. (Join-Path $PSScriptRoot 'ui\update-client.ps1')

function Restore-WorkerIdentityDisplay {
    if ($script:identityConfirmedThisRun) { return }
    if ($script:identityEventThisRun -and $script:identityEventThisRun.status -in @('signed_out','unknown')) {
        # A fresh sign-out/unknown result must never revive an older cached identity.
        Update-AccountIdentityDisplay $script:identityEventThisRun
        $identityStatus.Text = if ($script:identityEventThisRun.status -eq 'signed_out') {
            'Chưa đăng nhập Microsoft'
        } else { 'Chưa xác định tài khoản Microsoft' }
    } else { Update-AccountIdentityDisplay -ReadSaved }
}

function Show-WorkerStartError([string]$message) {
    [System.Windows.Forms.MessageBox]::Show($message, 'Lỗi') | Out-Null
}

function Start-Worker([bool]$loginOnly, [bool]$switchAccount = $false) {
    if ($script:process -and -not $script:process.HasExited) { return $false }
    if($script:accountQueue -and -not $script:accountQueue.Active){
        $script:accountQueue=$null
        $queueProgress.Text='Chỉ chạy tài khoản đang chọn.'
    }
    if ($script:process) { $script:process.Dispose(); $script:process = $null }
    $script:identityConfirmedThisRun = $false
    $script:identityEventThisRun = $null
    $script:stopRequested = $false
    try {
        $script:runData = $script:accountData
        New-Item -ItemType Directory -Path $script:runData -Force | Out-Null
        $script:logPath = Join-Path $script:runData 'current.log'
        foreach ($name in @('stop', 'resume', 'current.log', 'error.log')) {
            $path = Join-Path $script:runData $name
            if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
        }
        $script:lineCount = 0
        $log.Clear()
        $python = Join-Path $root '.runtime\python.exe'
        $worker = Join-Path $root 'app\worker.py'
        $runSearches=[int]$searches.Value; $runDelay=[int]$delay.Value; $continueSearches=$autoStop.Checked
        if($script:accountQueue -and $script:accountQueue.Active -and -not $loginOnly){
            $runSearches=$script:accountQueue.Settings.Searches; $runDelay=$script:accountQueue.Settings.Delay
            $continueSearches=$script:accountQueue.Settings.ContinueSearches
        }
        $arguments = '-u "{0}" --account {1} --searches {2} --delay {3}' -f $worker, $script:accountId, $runSearches, $runDelay
        if ($loginOnly) { $arguments += ' --login' }
        if ($switchAccount) { $arguments += ' --switch-account' }
        if ($continueSearches) { $arguments += ' --continue-searches' } else { $arguments += ' --quests-only' }
        $script:process = Start-UiWorkerProcess $python $arguments $root $script:logPath (Join-Path $script:runData 'error.log')
        $run.Enabled = $false
        $login.Enabled = $false
        $stop.Enabled = $true
        $script:loginOnly = $loginOnly -or $switchAccount
        $identityStatus.Text='Đang xác nhận tài khoản trong Edge...'
        $status.Text = if($script:loginOnly){'Đang mở Edge để đăng nhập...'}else{'Đang chạy...'}
        Set-UiState 'running'
        return $true
    } catch {
        $message = $_.Exception.Message
        Restore-WorkerIdentityDisplay
        $run.Enabled = $true
        $login.Enabled = $true
        $stop.Enabled = $false
        $resume.Enabled = $false
        $changeAccount.Enabled = $true
        Set-UiState 'error'
        $status.Text = 'Không mở được tiến trình chạy. ' + $message
        if(-not ($script:accountQueue -and $script:accountQueue.Active)){Show-WorkerStartError $message}
        return $false
    }
}
$login.Add_Click({ Start-Worker $true | Out-Null })
$run.Add_Click({ Start-RequestedRun })
$changeAccount.Add_Click({
    Stop-AccountQueue
    if ($script:process -and -not $script:process.HasExited) {
        $script:accountChangePending = $true
        $script:stopRequested = $true
        Set-UiState 'stopping'
        $changeAccount.Enabled = $false
        $resume.Enabled = $false
        [IO.File]::WriteAllText((Join-Path $script:runData 'stop'), '')
        $status.Text = 'Đang dừng tài khoản hiện tại trước khi đổi...'
    } else {
        try { Show-AccountPicker } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Tài khoản') | Out-Null }
    }
})
$stop.Add_Click({
    Stop-AccountQueue
    $script:stopRequested = $true
    $resume.Enabled = $false
    Set-UiState 'stopping'
    [IO.File]::WriteAllText((Join-Path $script:runData 'stop'), '')
    $status.Text = 'Đang dừng (có thể chờ tải trang tối đa 30 giây)...'
})
$resume.Add_Click({
    [IO.File]::WriteAllText((Join-Path $script:runData 'resume'), '')
    $resume.Enabled = $false
})
$folder.Add_Click({
    if($script:accountQueue -and -not $script:accountQueue.Active -and (Test-Path -LiteralPath $script:accountQueue.ReportPath)){
        Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $script:accountQueue.ReportPath)
        return
    }
    New-Item -ItemType Directory -Path $script:accountData -Force | Out-Null
    Start-Process explorer.exe -ArgumentList ('"{0}"' -f $script:accountData)
})
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 400
function Update-WorkerUi {
    if (-not $script:process) { return }
    if (Test-Path -LiteralPath $script:logPath) {
        $batch = Read-UiLogBatch $script:logPath $script:lineCount
        if ($null -ne $batch) {
        foreach ($line in $batch.Lines) {
            try {
                $event = $line | ConvertFrom-Json
                if($event.account_identity -and $event.account_identity.profile_id -eq $script:accountId){
                    $script:identityEventThisRun = $event.account_identity
                    $script:identityConfirmedThisRun = $event.account_identity.status -eq 'verified'
                    Update-AccountIdentityDisplay $event.account_identity
                }
                $log.AppendText(('{0}  {1}' -f (Get-Date -Format 'HH:mm:ss'), $event.message) + "`r`n")
                $log.SelectionStart = $log.TextLength
                $log.ScrollToCaret()
                $status.Text = $event.message
                if ($null -ne $event.waiting) {
                    $resume.Enabled = [bool]$event.waiting -and -not $script:accountChangePending -and -not $script:stopRequested
                    if (-not $script:stopRequested) {
                        if ($event.waiting) { Set-UiState 'waiting' } else { Set-UiState 'running' }
                    }
                }
            } catch { }
        }
        $script:lineCount = $batch.NextOffset
        }
    }
    if ($script:process.HasExited) {
        $exitCode = Get-UiWorkerExitCode $script:process
        if ($exitCode -ne 0) {
            Set-UiState 'error'
            $status.Text = 'Chạy bị lỗi. Xem nhật ký bên dưới và error.log trong Báo cáo.'
        } elseif ($script:stopRequested) {
            Set-UiState 'stopped'
            $status.Text = 'Đã dừng theo yêu cầu.'
        } elseif ($script:loginOnly) {
            Set-UiState 'idle'
            $status.Text = 'Đã lưu đăng nhập. Bấm Bắt đầu để chạy.'
        } else { Set-UiState 'stopped' }
        Restore-WorkerIdentityDisplay
        $script:process.Dispose()
        $script:process = $null
        if($script:accountQueue -and $script:accountQueue.Active){
            Complete-QueuedAccount $exitCode
            if($script:process){return}
        }
        $run.Enabled = $true
        $login.Enabled = $true
        $stop.Enabled = $false
        $resume.Enabled = $false
        $changeAccount.Enabled = $true
        if ($script:accountChangePending) {
            $script:accountChangePending = $false
            try { Show-AccountPicker } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Tài khoản') | Out-Null }
        }
    }
}
$timer.Add_Tick({ Update-WorkerUi })
$form.Add_FormClosing({
    param($sender, $eventArgs)
    if ($script:process -and -not $script:process.HasExited) {
        Stop-AccountQueue
        $script:stopRequested = $true
        $resume.Enabled = $false
        Set-UiState 'stopping'
        $script:accountChangePending = $false
        [IO.File]::WriteAllText((Join-Path $script:runData 'stop'), '')
        $status.Text = 'Đang dừng. Đợi kết thúc rồi đóng cửa sổ.'
        $eventArgs.Cancel = $true
    }
})
if ($SmokeTest) {
    if (-not $appearanceImage) { throw 'Appearance image is missing.' }
    if ($PreviewPath) {
        $form.StartPosition = 'Manual'
        $form.Location = New-Object Drawing.Point(-20000, -20000)
        $form.ShowInTaskbar = $false
        $form.Show()
        [Windows.Forms.Application]::DoEvents()
        $form.PerformLayout()
        $form.Refresh()
        $preview = New-Object Drawing.Bitmap($form.Width, $form.Height)
        try {
            $form.DrawToBitmap($preview, (New-Object Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
            $preview.Save($PreviewPath, [Drawing.Imaging.ImageFormat]::Png)
        } finally { $preview.Dispose() }
        $form.Hide()
    }
    if ($searches.Value -ne 30 -or $delay.Value -ne 15 -or -not $autoStop.Checked -or -not $runAllAccounts.Checked) { throw 'Default settings changed unexpectedly.' }
    if($script:process -or ($script:accountQueue -and $script:accountQueue.Active)){throw 'App started work without a Start click.'}
    Write-Output ('GUI smoke test OK: modern layout; appearance {0}x{1}' -f $appearanceImage.Width, $appearanceImage.Height)
    $form.Dispose()
    if ($windowIcon) { $windowIcon.Dispose() }
    $appearanceImage.Dispose()
    $timer.Dispose()
    $mutex.ReleaseMutex()
    $mutex.Dispose()
    exit
}
$timer.Start()
[System.Windows.Forms.Application]::Run($form)
$timer.Dispose()
if ($windowIcon) { $windowIcon.Dispose() }
if ($appearanceImage) { $appearanceImage.Dispose() }
$mutex.ReleaseMutex()
$mutex.Dispose()
