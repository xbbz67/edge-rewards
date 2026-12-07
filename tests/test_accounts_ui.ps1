$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent $PSScriptRoot
Add-Type -Path (Join-Path $root 'app\ui\Controls.cs') -ReferencedAssemblies System.Windows.Forms,System.Drawing
[EdgeRewards.UI.Typography]::Initialize((Join-Path $root 'assets\fonts'))
$data = Join-Path $root ('data\account-ui-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $data -Force | Out-Null
. (Join-Path $root 'app\accounts.ps1')
$form = New-Object Windows.Forms.Form
$form.Font = New-Object Drawing.Font('Segoe UI', 10)
$form.Location = New-Object Drawing.Point(-20000,-20000)
$form.StartPosition = 'Manual'
$form.ShowInTaskbar = $false
$form.BackColor = [Drawing.Color]::FromArgb(27,23,21)
$form.ForeColor = [Drawing.Color]::White
$log = New-Object Windows.Forms.TextBox
$accountLabel = New-Object Windows.Forms.Label
$status = New-Object Windows.Forms.Label
$script:loginStarts = 0
$script:pickerMode = 'choose'
$script:confirmRemoval = $true
function Confirm-AccountRemoval($owner, [string]$name) { return $script:confirmRemoval }
function Start-Worker([bool]$loginOnly, [bool]$switchAccount = $false) {
    if (-not $loginOnly) { throw 'Account selection must never start reward tasks.' }
    if (-not $switchAccount) { throw 'Account selection must request a fresh interactive login.' }
    $script:loginStarts++
}
$timer = New-Object Windows.Forms.Timer
$entryTimer = New-Object Windows.Forms.Timer
$entryTimer.Interval = 100
$entryTimer.Add_Tick({
    foreach ($window in @([Windows.Forms.Application]::OpenForms)) {
        if ($window.Text -eq 'Thêm tài khoản') {
            $entryTimer.Stop()
            @($window.Controls | Where-Object { $_ -is [Windows.Forms.TextBox] })[0].Text = 'Brand new account'
            @($window.Controls | Where-Object { $_ -is [Windows.Forms.Button] })[0].PerformClick()
            break
        }
    }
})
$timer.Interval = 100
$timer.Add_Tick({
    foreach ($window in @([Windows.Forms.Application]::OpenForms)) {
        if ($window.Text -eq 'Đổi tài khoản') {
            if ($script:pickerMode -eq 'delete') {
                $timer.Stop()
                $list = @($window.Controls | Where-Object { $_ -is [Windows.Forms.ListBox] })[0]
                $list.SelectedIndex = $script:deleteIndex
                @($window.Controls | Where-Object { $_.Text -eq 'Xóa tài khoản' })[0].PerformClick()
                @($window.Controls | Where-Object { $_.Text -eq 'Hủy' })[0].PerformClick()
                break
            }
            if ($script:pickerMode -eq 'add') {
                $script:pickerMode = 'choose'
                $entryTimer.Start()
                @($window.Controls | Where-Object { $_.Text -eq 'Thêm tài khoản' })[0].PerformClick()
                break
            }
            $list = @($window.Controls | Where-Object { $_ -is [Windows.Forms.ListBox] })[0]
            $list.SelectedIndex = $list.Items.Count - 1
            @($window.Controls | Where-Object { $_.Text -eq 'Chọn' })[0].PerformClick()
            break
        }
    }
})
try {
    Initialize-Accounts
    if ($script:accountId -ne 'default') { throw 'Legacy account not selected.' }
    $id = [Guid]::NewGuid().ToString('N')
    $script:accounts.accounts += [pscustomobject]@{id=$id; name='Second account'}
    $timer.Start()
    Show-AccountPicker
    $timer.Stop()
    if ($script:accountId -ne $id -or $script:loginStarts -ne 1) { throw 'New profile selection/login failed.' }
    $saved = Get-Content -LiteralPath (Join-Path $data 'accounts.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($saved.active -ne $id -or @($saved.accounts).Count -ne 2) { throw 'Account registry save failed.' }
    New-Item -ItemType Directory -Path $script:accountData -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $script:accountData 'session-ready'), '')
    $timer.Start()
    Show-AccountPicker
    $timer.Stop()
    if ($script:loginStarts -ne 2) { throw 'Saved session marker incorrectly bypassed account login.' }
    $script:pickerMode = 'add'
    $timer.Start()
    Show-AccountPicker
    $timer.Stop()
    if ($script:loginStarts -ne 3 -or @($script:accounts.accounts).Count -ne 3 -or $accountLabel.Text -notlike '*Brand new account') {
        throw 'Add-account dialog did not create and select a separate profile.'
    }
    $activeId=$script:accountId
    $script:pickerMode='delete'; $script:deleteIndex=1
    $script:confirmRemoval=$false
    $timer.Start(); Show-AccountPicker; $timer.Stop()
    if (@($script:accounts.accounts).Count -ne 3) { throw 'Cancel deletion removed an account.' }
    $script:confirmRemoval=$true
    $timer.Start(); Show-AccountPicker; $timer.Stop()
    if (@($script:accounts.accounts).Count -ne 2 -or $script:accountId -ne $activeId) { throw 'Deleting inactive account changed the active account.' }
    if (-not (Test-Path -LiteralPath (Join-Path (Get-AccountDirectory $id) 'session-ready'))) { throw 'Account deletion removed session data.' }
    $script:deleteIndex=1
    $timer.Start(); Show-AccountPicker; $timer.Stop()
    if (@($script:accounts.accounts).Count -ne 1 -or $script:accountId -ne 'default') { throw 'Deleting active account did not select a remaining account.' }
    $script:deleteIndex=0
    $timer.Start(); Show-AccountPicker; $timer.Stop()
    if (@($script:accounts.accounts).Count -ne 1 -or $script:accountId -eq 'default' -or $accountLabel.Text -ne 'Chưa đăng nhập') { throw 'Deleting last account did not leave a fresh signed-out profile.' }
    if ($script:loginStarts -ne 3) { throw 'Deletion started login or tasks unexpectedly.' }
    Initialize-Accounts
    if ($script:accountId -eq 'default') { throw 'Account deletion did not persist.' }
    Write-Output 'Account picker: login, add, delete inactive/active/last, cancel, persistence and session preservation passed.'
} finally {
    $timer.Stop(); $timer.Dispose(); $entryTimer.Stop(); $entryTimer.Dispose(); $form.Dispose(); $log.Dispose(); $accountLabel.Dispose(); $status.Dispose()
    $resolved = (Resolve-Path -LiteralPath $data).Path
    if (-not $resolved.StartsWith((Join-Path $root 'data') + '\account-ui-test-', [StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid test cleanup path' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
