$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$workspace=Split-Path -Parent $PSScriptRoot
Add-Type -Path (Join-Path $workspace 'app\ui\Controls.cs') -ReferencedAssemblies System.Windows.Forms,System.Drawing
[EdgeRewards.UI.Typography]::Initialize((Join-Path $workspace 'assets\fonts'))
$fixture=Join-Path $workspace ('data\account-rename-test-'+[Guid]::NewGuid().ToString('N'))
$root=$fixture
$data=Join-Path $fixture 'data'
$null=New-Item -ItemType Directory -Path $data -Force
. (Join-Path $workspace 'app\accounts.ps1')
. (Join-Path $workspace 'app\ui\account-identity.ps1')
function Assert-Rename($condition,[string]$message){if(-not $condition){throw $message}}
function Assert-Rejected([scriptblock]$action,[string]$message){
    $rejected=$false;try{& $action|Out-Null}catch{$rejected=$true};Assert-Rename $rejected $message
}
function Write-RenameFixture([string]$relative,[string]$content){
    $path=Join-Path $data $relative
    $null=New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force
    [IO.File]::WriteAllText($path,$content,(New-Object Text.UTF8Encoding($true)))
}
function Assert-RenameLayout($parent){
    foreach($child in $parent.Controls){
        Assert-Rename ($child.Left -ge 0 -and $child.Top -ge 0 -and $child.Right -le $parent.ClientSize.Width -and $child.Bottom -le $parent.ClientSize.Height) ('Rename control is clipped: '+$child.GetType().Name+' '+$child.Text+' '+$child.Bounds+' in '+$parent.ClientSize)
        if($child -is [Windows.Forms.Button]){
            $caption=[Windows.Forms.TextRenderer]::MeasureText($child.Text,$child.Font)
            Assert-Rename ($caption.Width -le $child.ClientSize.Width -and $caption.Height -le $child.ClientSize.Height) ('Rename button caption does not fit: '+$child.Text)
        }
        if($child -is [Windows.Forms.Label] -and $child.AutoSize){
            $preferred=$child.GetPreferredSize((New-Object Drawing.Size($child.Width,0)))
            Assert-Rename ($child.Height -ge $preferred.Height) ('Rename label is clipped: '+$child.Text)
        }
        Assert-RenameLayout $child
    }
}
$form=New-Object Windows.Forms.Form
$form.StartPosition='Manual';$form.Location=New-Object Drawing.Point(-20000,-20000);$form.ShowInTaskbar=$false
$accountLabel=New-Object Windows.Forms.Label
$accountEmail=New-Object Windows.Forms.Label
$accountProfile=New-Object Windows.Forms.Label
$identityStatus=New-Object Windows.Forms.Label
$status=New-Object Windows.Forms.Label
$log=New-Object Windows.Forms.TextBox
$script:loginStarts=0
function Start-Worker { $script:loginStarts++ }
function Set-UiState([string]$state){}
$inactiveId='a'*32
$registry=Join-Path $data 'accounts.json'
$pickerTimer=New-Object Windows.Forms.Timer
$entryTimer=New-Object Windows.Forms.Timer
$watchdog=New-Object Windows.Forms.Timer
$pickerTimer.Interval=70;$entryTimer.Interval=70;$watchdog.Interval=8000
$watchdog.Add_Tick({
    $watchdog.Stop();$pickerTimer.Stop();$entryTimer.Stop()
    $script:uiFailure='Rename test timed out; a modal dialog did not complete.'
    foreach($window in @([Windows.Forms.Application]::OpenForms)){
        if($window -ne $form){$window.DialogResult='Cancel';$window.Close()}
    }
})
$entryTimer.Add_Tick({
    $window=@([Windows.Forms.Application]::OpenForms|Where-Object{$_.Text -eq 'Đổi tên tài khoản'})|Select-Object -First 1
    if(-not $window){return}
    $entryTimer.Stop()
    try{
        $input=$window.Controls.Find('RenameInput',$true)[0]
        $save=$window.Controls.Find('RenameSave',$true)[0]
        $cancel=$window.Controls.Find('RenameCancel',$true)[0]
        $errorLabel=$window.Controls.Find('RenameError',$true)[0]
        Assert-Rename ($null -ne $input -and $null -ne $save -and $null -ne $cancel -and $null -ne $errorLabel) 'Rename dialog controls are missing.'
        Assert-Rename ($input.Text -ceq $script:renameCase.Before) 'Rename input did not contain the selected profile alias.'
        Assert-Rename ($input.MaxLength -eq 60) 'Rename input does not enforce its editing limit.'
        Assert-RenameLayout $window
        $input.Text=$script:renameCase.Text
        if($script:renameCase.Action -eq 'cancel'){$cancel.PerformClick();return}
        $save.PerformClick()
        if($script:renameCase.Action -eq 'reject'){
            Assert-Rename ($window.DialogResult -ne 'OK' -and $window.Visible) 'Invalid or unsaved name closed the dialog as successful.'
            Assert-Rename (-not [string]::IsNullOrWhiteSpace($errorLabel.Text)) 'Rename failure did not explain the error inline.'
            $window.PerformLayout();Assert-RenameLayout $window
            $cancel.PerformClick()
        }else{
            Assert-Rename ($window.DialogResult -eq 'OK') 'Valid rename did not close as successful.'
        }
    }catch{
        $script:uiFailure=$_.Exception.Message
        $window.DialogResult='Cancel';$window.Close()
    }
})
$pickerTimer.Add_Tick({
    $window=@([Windows.Forms.Application]::OpenForms|Where-Object{$_.Text -eq 'Đổi tài khoản'})|Select-Object -First 1
    if(-not $window){return}
    $pickerTimer.Stop()
    try{
        $list=@($window.Controls|Where-Object{$_ -is [Windows.Forms.ListBox]})[0]
        $list.SelectedIndex=$script:renameCase.Index
        $rename=$window.Controls.Find('RenameAccount',$true)[0]
        Assert-Rename ($null -ne $rename -and $rename.Enabled) 'Picker has no usable rename action.'
        Assert-RenameLayout $window
        $entryTimer.Start();$rename.PerformClick();$entryTimer.Stop()
        if(-not $script:uiFailure -and $script:renameCase.Action -eq 'save'){
            Assert-Rename ([string]$list.Items[$script:renameCase.Index] -ceq $script:renameCase.Text.Trim()) 'Picker did not refresh the renamed alias.'
            Assert-Rename ($list.SelectedIndex -eq $script:renameCase.Index) 'Rename changed the picker selection.'
        }
    }catch{$script:uiFailure=$_.Exception.Message}
    @($window.Controls|Where-Object{$_.Text -eq 'Hủy'})[0].PerformClick()
})
function Run-RenameCase([int]$index,[string]$text,[string]$action='save'){
    $before=[IO.File]::ReadAllText($registry)
    $script:renameCase=@{Index=$index;Text=$text;Action=$action;Before=[string]$script:accounts.accounts[$index].name}
    $script:uiFailure=''
    $pickerTimer.Start();$watchdog.Start()
    try{Show-AccountPicker}finally{$pickerTimer.Stop();$entryTimer.Stop();$watchdog.Stop()}
    if($script:uiFailure){throw $script:uiFailure}
    if($action -ne 'save'){
        Assert-Rename ([IO.File]::ReadAllText($registry) -ceq $before) 'Rejected/cancelled rename modified the registry.'
        Assert-Rename ($script:accounts.accounts[$index].name -ceq $script:renameCase.Before) 'Rejected/cancelled rename modified in-memory names.'
    }
}
try{
    $document=[pscustomobject]@{schema_version=1;active='default';accounts=@(
        [pscustomobject]@{id='default';name='Cá nhân'},[pscustomobject]@{id=$inactiveId;name='Công việc'}
    )}
    $before=$document|ConvertTo-Json -Depth 5 -Compress
    $changed=Get-RenamedAccountDocument $document 'default' '  Tài khoản học tập  '
    Assert-Rename ($changed.accounts[0].name -ceq 'Tài khoản học tập' -and $changed.active -eq 'default' -and $changed.accounts[1].id -ceq $inactiveId) 'Validated rename did not preserve aliases, IDs or active selection.'
    Assert-Rename (($document|ConvertTo-Json -Depth 5 -Compress) -ceq $before) 'Rename helper changed the input before it was saved.'
    $same=Get-RenamedAccountDocument $document 'default' 'Cá nhân'
    Assert-Rename ($same.accounts[0].name -ceq 'Cá nhân') 'Saving the same alias was rejected as a duplicate.'
    foreach($bad in @('', '   ', 'cÔNG VIỆC', ('x'*61), "bad`nname", "bad`tname")){
        Assert-Rejected {Get-RenamedAccountDocument $document 'default' $bad} ('Invalid alias accepted: '+$bad)
    }
    Assert-Rejected {Get-RenamedAccountDocument $document ('b'*32) 'Missing profile'} 'Rename accepted an unknown account ID.'
    $maximum=Get-RenamedAccountDocument $document 'default' ('x'*60)
    Assert-Rename ($maximum.accounts[0].name.Length -eq 60) 'Maximum supported alias was rejected.'

    Save-Accounts $document
    Initialize-Accounts
    Write-RenameFixture 'identity.json' '{"profile_id":"default","status":"verified","name":"Microsoft Display Name","email":"account@example.org"}'
    Write-RenameFixture 'edge-profile\Default\Cookies' 'private-default-cookie-marker'
    Write-RenameFixture ('accounts\'+$inactiveId+'\edge-profile\Default\Cookies') 'private-inactive-cookie-marker'
    Write-RenameFixture ('accounts\'+$inactiveId+'\report.json') 'private-report-marker'
    Update-AccountIdentityDisplay -ReadSaved
    $activeDirectory=$script:accountData
    $runDirectory=$script:runData
    Run-RenameCase 0 '  Cá nhân • Học tập  '
    Assert-Rename ($script:accountId -ceq 'default' -and $script:accountData -ceq $activeDirectory -and $script:runData -ceq $runDirectory) 'Renaming the active profile changed its identity or data path.'
    Assert-Rename ($accountProfile.Text -ceq 'Hồ sơ: Cá nhân • Học tập') 'Active profile alias did not refresh in the sidebar.'
    Assert-Rename ($accountLabel.Text -ceq 'Microsoft Display Name' -and $accountEmail.Text -ceq 'account@example.org') 'Renaming a profile replaced its Microsoft identity.'
    $saved=[IO.File]::ReadAllText($registry)|ConvertFrom-Json
    Assert-Rename ($saved.accounts[0].name -ceq 'Cá nhân • Học tập') 'Active alias did not persist when picker was cancelled.'

    Run-RenameCase 1 'Công việc mới'
    Assert-Rename ($script:accountId -ceq 'default' -and $accountProfile.Text -ceq 'Hồ sơ: Cá nhân • Học tập') 'Renaming an inactive profile switched the active profile or alias.'
    Initialize-Accounts
    Assert-Rename ($script:accounts.accounts[1].name -ceq 'Công việc mới') 'Inactive alias did not persist after reloading the account registry.'
    Run-RenameCase 1 'Tên bỏ dở' 'cancel'
    Run-RenameCase 1 '   ' 'reject'
    Run-RenameCase 1 'cÁ NHÂN • hỌC TẬP' 'reject'
    $locked=[IO.File]::Open($registry,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{Run-RenameCase 1 'Không được lưu' 'reject'}finally{$locked.Dispose()}

    Assert-Rename ($script:loginStarts -eq 0) 'Rename started login or reward work.'
    Assert-Rename ([IO.File]::ReadAllText((Join-Path $data 'edge-profile\Default\Cookies')) -ceq 'private-default-cookie-marker') 'Default session data changed.'
    Assert-Rename ([IO.File]::ReadAllText((Join-Path $data ('accounts\'+$inactiveId+'\edge-profile\Default\Cookies'))) -ceq 'private-inactive-cookie-marker') 'Inactive session data changed.'
    Assert-Rename ([IO.File]::ReadAllText((Join-Path $data ('accounts\'+$inactiveId+'\report.json'))) -ceq 'private-report-marker') 'Profile report data changed.'
    Write-Output 'Account rename: active/inactive picker actions, persisted aliases, same IDs/data, Microsoft identity, Unicode/trim, validation, cancel, write failure and no login/work passed.'
}finally{
    $pickerTimer.Stop();$pickerTimer.Dispose();$entryTimer.Stop();$entryTimer.Dispose();$watchdog.Stop();$watchdog.Dispose()
    foreach($control in @($form,$accountLabel,$accountEmail,$accountProfile,$identityStatus,$status,$log)){$control.Dispose()}
    $resolved=[IO.Path]::GetFullPath($fixture)
    $allowed=[IO.Path]::GetFullPath((Join-Path $workspace 'data'))+'\account-rename-test-'
    if(-not $resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe rename fixture cleanup.'}
    if(Test-Path -LiteralPath $resolved){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
