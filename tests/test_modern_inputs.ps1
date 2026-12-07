$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$root=Split-Path -Parent $PSScriptRoot
Add-Type -Path (Join-Path $root 'app\ui\Controls.cs') -ReferencedAssemblies System.Windows.Forms,System.Drawing
[EdgeRewards.UI.Typography]::Initialize((Join-Path $root 'assets\fonts'))
function Assert-Input($condition,[string]$message){if(-not $condition){throw $message}}
$form=New-Object Windows.Forms.Form
$form.StartPosition='Manual';$form.Location=New-Object Drawing.Point(-20000,-20000)
$form.ShowInTaskbar=$false;$form.ClientSize=New-Object Drawing.Size(640,220)
$number=New-Object EdgeRewards.UI.NumberField
$number.Font=[EdgeRewards.UI.Typography]::Create(15,$true)
$number.SetBounds(20,20,300,56)
$number.Minimum=0;$number.Maximum=60;$number.Value=30
$toggle=New-Object EdgeRewards.UI.SwitchField
$toggle.Font=[EdgeRewards.UI.Typography]::Create(10,$false)
$toggle.Text='Làm cả search và quest rồi tự dừng'
$toggle.SetBounds(20,100,580,58)
$form.Controls.AddRange(@($number,$toggle))
$script:numberChanges=0;$script:switchChanges=0
$number.Add_ValueChanged({$script:numberChanges++})
$toggle.Add_CheckedChanged({$script:switchChanges++})
try{
    $form.Show();[Windows.Forms.Application]::DoEvents()
    Assert-Input ($number.Editor -is [Windows.Forms.TextBox]) 'Number field is missing its editable textbox.'
    Assert-Input ($number.PlusButton -is [Windows.Forms.Button] -and $number.MinusButton -is [Windows.Forms.Button]) 'Number field is missing its accessible +/- buttons.'
    $number.PlusButton.PerformClick()
    Assert-Input ($number.Value -eq 31 -and $script:numberChanges -eq 1) 'The visible + button did not change the value once.'
    $number.MinusButton.PerformClick()
    Assert-Input ($number.Value -eq 30 -and $script:numberChanges -eq 2) 'The visible minus button did not change the value once.'
    $number.Editor.Text='42';$number.CommitEdit()
    Assert-Input ($number.Value -eq 42 -and $number.Editor.Text -eq '42') 'Typed value was not committed.'
    $number.Editor.Text='abc';$number.CommitEdit()
    Assert-Input ($number.Value -eq 42 -and $number.Editor.Text -eq '42') 'Invalid input was not restored to the previous value.'
    $number.Editor.Text='';$number.CommitEdit()
    Assert-Input ($number.Value -eq 42 -and $number.Editor.Text -eq '42') 'Blank input changed the previous value.'
    $number.Editor.Text='999';$number.CommitEdit()
    Assert-Input ($number.Value -eq 60) 'Typed value exceeded maximum.'
    $number.PlusButton.PerformClick()
    Assert-Input ($number.Value -eq 60) 'The + button exceeded maximum.'
    $number.Editor.Text='-5';$number.CommitEdit()
    Assert-Input ($number.Value -eq 0) 'Typed value went below minimum.'
    $number.MinusButton.PerformClick()
    Assert-Input ($number.Value -eq 0) 'The minus button went below minimum.'
    $rejected=$false
    try{$number.Value=61}catch{
        $exception=$_.Exception
        while($exception.InnerException){$exception=$exception.InnerException}
        $rejected=$exception -is [ArgumentOutOfRangeException]
    }
    Assert-Input $rejected 'Out-of-range programmatic values were not rejected.'
    $number.Value=15;$number.Enabled=$false
    $number.PlusButton.PerformClick();$number.MinusButton.PerformClick()
    Assert-Input ($number.Value -eq 15) 'Disabled number buttons changed the value.'
    $number.Enabled=$true
    $number.Minimum=5;$number.Maximum=120;$number.Value=5
    $number.DownButton()
    Assert-Input ($number.Value -eq 5) 'Delay range went below five seconds.'
    $number.Editor.Text='27';$number.UpButton()
    Assert-Input ($number.Value -eq 28) 'Stepping ignored the typed value.'
    $number.FieldName='Nghỉ mỗi lượt'
    $number.Value=120;$number.Width=140
    $number.PerformLayout();[Windows.Forms.Application]::DoEvents()
    $threeDigits=[Windows.Forms.TextRenderer]::MeasureText('120',$number.Editor.Font)
    Assert-Input ($number.Editor.Width -ge $threeDigits.Width) ('Narrow delay field clips 120: editor='+$number.Editor.Width+' text='+$threeDigits.Width)
    Assert-Input ($number.Editor.Right -le $number.MinusButton.Left -and $number.PlusButton.Right -le $number.ClientSize.Width) 'Narrow number editor overlaps its buttons.'
    Assert-Input ($number.Editor.AccessibleName -eq 'Nghỉ mỗi lượt') 'Number field name was not exposed to its editor.'
    $keyDown=[Windows.Forms.Control].GetMethod('OnKeyDown',[Reflection.BindingFlags]'Instance,NonPublic')
    $number.Editor.Text='27'
    $enter=New-Object Windows.Forms.KeyEventArgs([Windows.Forms.Keys]::Enter)
    $null=$keyDown.Invoke($number.Editor,[object[]]@($enter.PSObject.BaseObject))
    Assert-Input ($number.Value -eq 27 -and $enter.SuppressKeyPress) 'Enter did not commit the typed value once.'
    $up=New-Object Windows.Forms.KeyEventArgs([Windows.Forms.Keys]::Up)
    $null=$keyDown.Invoke($number.Editor,[object[]]@($up.PSObject.BaseObject))
    Assert-Input ($number.Value -eq 28 -and $up.SuppressKeyPress) 'Up-arrow did not increase the value once.'
    $down=New-Object Windows.Forms.KeyEventArgs([Windows.Forms.Keys]::Down)
    $null=$keyDown.Invoke($number.Editor,[object[]]@($down.PSObject.BaseObject))
    Assert-Input ($number.Value -eq 27 -and $down.SuppressKeyPress) 'Down-arrow did not decrease the value once.'

    $toggle.Checked=$false;$script:switchChanges=0
    $toggle.Toggle()
    Assert-Input ($toggle.Checked -and $script:switchChanges -eq 1) 'Toggle did not raise exactly one checked event.'
    $toggle.Checked=$true
    Assert-Input ($script:switchChanges -eq 1) 'Setting the current checked value raised a duplicate event.'
    $caption=@($toggle.Controls|Where-Object{$_ -is [Windows.Forms.Label]})[0]
    Assert-Input ($null -ne $caption -and $caption.Text -eq $toggle.Text) 'Switch caption is not rendered by a native label.'
    $click=[Windows.Forms.Control].GetMethod('OnClick',[Reflection.BindingFlags]'Instance,NonPublic')
    $null=$click.Invoke($caption,@([EventArgs]::Empty))
    Assert-Input (-not $toggle.Checked -and $script:switchChanges -eq 2) 'Clicking the switch caption did not toggle once.'
    $toggle.Enabled=$false;$toggle.Toggle()
    Assert-Input (-not $toggle.Checked -and $script:switchChanges -eq 2) 'Disabled switch accepted user toggling.'
    Write-Output 'Modern inputs: +/- clicks, typing/keyboard, invalid input, limits, narrow 120, disabled states and switch caption/events passed.'
}finally{$form.Dispose()}
