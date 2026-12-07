function Get-AccountDirectory([string]$accountId) {
    if ($accountId -ceq 'default') { return $data }
    if ($accountId -cnotmatch '^[a-f0-9]{32}$') { throw 'Invalid account ID.' }
    return Join-Path $data ('accounts\' + $accountId)
}

function Save-Accounts($document) {
    $path = Join-Path $data 'accounts.json'
    $temporary = $path + '.tmp'
    [IO.File]::WriteAllText($temporary, ($document | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))
    if (Test-Path -LiteralPath $path) { [IO.File]::Replace($temporary, $path, ($path + '.bak')) }
    else { [IO.File]::Move($temporary, $path) }
}

function Initialize-Accounts {
    $path = Join-Path $data 'accounts.json'
    if (Test-Path -LiteralPath $path) {
        $script:accounts = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | ConvertFrom-Json -ErrorAction Stop
    } else {
        $script:accounts = [pscustomobject]@{schema_version=1; active='default'; accounts=@(
            [pscustomobject]@{id='default'; name='Tài khoản hiện tại'}
        )}
        Save-Accounts $script:accounts
    }
    if (-not @($script:accounts.accounts).Count) { throw 'Account list is empty.' }
    foreach ($item in $script:accounts.accounts) { $null = Get-AccountDirectory $item.id }
    $selected = @($script:accounts.accounts | Where-Object { $_.id -eq $script:accounts.active })
    if ($selected.Count -ne 1) { throw 'Selected account is missing from data/accounts.json.' }
    $script:accountId = $selected[0].id
    $script:accountData = Get-AccountDirectory $script:accountId
    $script:runData = $script:accountData
}

function New-AccountFont([single]$size, [bool]$bold = $false) {
    if ('EdgeRewards.UI.Typography' -as [type]) {
        return [EdgeRewards.UI.Typography]::Create($size, $bold)
    }
    $style = if ($bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }
    return New-Object Drawing.Font('Segoe UI Variable Text', $size, $style)
}

function New-AccountActionButton([string]$text, [bool]$primary = $false) {
    $type = 'EdgeRewards.UI.ActionButton' -as [type]
    if ($type) { $button = New-Object $type.FullName }
    else { $button = New-Object Windows.Forms.Button }
    $button.Text = $text
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderSize = 1
    $button.FlatAppearance.BorderColor = [Drawing.ColorTranslator]::FromHtml('#426489')
    $button.FlatAppearance.MouseOverBackColor = [Drawing.ColorTranslator]::FromHtml('#2B4E72')
    $button.FlatAppearance.MouseDownBackColor = [Drawing.ColorTranslator]::FromHtml('#32597F')
    $button.BackColor = [Drawing.ColorTranslator]::FromHtml('#18324F')
    $button.ForeColor = [Drawing.ColorTranslator]::FromHtml('#F1F6FF')
    $button.UseVisualStyleBackColor = $false
    $button.Font = New-AccountFont 10
    $button.Cursor = [Windows.Forms.Cursors]::Hand
    if ($type) {
        $button.BorderColor = [Drawing.ColorTranslator]::FromHtml('#426489')
        $button.CornerRadius = 16
    }
    if ($primary) {
        $button.BackColor = [Drawing.ColorTranslator]::FromHtml('#B6E4F2')
        $button.ForeColor = [Drawing.ColorTranslator]::FromHtml('#163552')
        $button.FlatAppearance.BorderColor = $button.BackColor
        if ($type) { $button.BorderColor = $button.BackColor }
        $button.FlatAppearance.MouseOverBackColor = [Drawing.ColorTranslator]::FromHtml('#CEF0FA')
        $button.FlatAppearance.MouseDownBackColor = [Drawing.ColorTranslator]::FromHtml('#99CFDF')
        $button.Font = New-AccountFont 10 $true
    }
    return $button
}

function Confirm-AccountRemoval($owner, [string]$name) {
    $message = 'Xóa "' + $name + '" khỏi danh sách tài khoản của app?' + "`r`n`r`n" +
        'Phiên Edge và báo cáo trên máy được giữ lại. Thao tác này không xóa tài khoản Microsoft.'
    return [Windows.Forms.MessageBox]::Show($owner, $message, 'Xóa tài khoản', 'YesNo', 'Warning', 'Button2') -eq 'Yes'
}

function Show-AccountPicker {
    $picker = New-Object Windows.Forms.Form
    $picker.Text = 'Đổi tài khoản'
    $picker.ClientSize = New-Object Drawing.Size(480, 472)
    $picker.FormBorderStyle = 'FixedDialog'
    $picker.MaximizeBox = $false
    $picker.MinimizeBox = $false
    $picker.StartPosition = 'CenterParent'
    $picker.Font = New-AccountFont 10
    $picker.BackColor = [Drawing.ColorTranslator]::FromHtml('#172844')
    $picker.ForeColor = [Drawing.ColorTranslator]::FromHtml('#F1F6FF')
    if ('EdgeRewards.UI.WindowTheme' -as [type]) {
        $picker.Add_HandleCreated({ param($sender,$eventArgs) [EdgeRewards.UI.WindowTheme]::Apply($sender) })
    }
    $heading = New-Object Windows.Forms.Label
    $heading.Text = 'Chọn tài khoản'
    $heading.SetBounds(24, 22, 432, 34)
    $heading.Font = New-AccountFont 18 $true
    $picker.Controls.Add($heading)
    $description = New-Object Windows.Forms.Label
    $description.Text = 'Chọn phiên đã lưu hoặc thêm tài khoản mới. Mỗi tài khoản có phiên Edge riêng.'
    $description.SetBounds(24, 68, 432, 42)
    $description.ForeColor = [Drawing.ColorTranslator]::FromHtml('#B2C5DE')
    $picker.Controls.Add($description)
    $list = New-Object Windows.Forms.ListBox
    $list.SetBounds(24, 120, 432, 214)
    $list.BackColor = [Drawing.ColorTranslator]::FromHtml('#213D60')
    $list.ForeColor = $picker.ForeColor
    $list.BorderStyle = 'None'
    $list.Font = New-AccountFont 10
    $list.IntegralHeight = $false
    $list.DrawMode = 'OwnerDrawFixed'
    $list.ItemHeight = 44
    $list.Add_DrawItem({
        param($sender, $eventArgs)
        if ($eventArgs.Index -lt 0) { return }
        $selected = ($eventArgs.State -band [Windows.Forms.DrawItemState]::Selected) -ne 0
        $color = if ($selected) { [Drawing.ColorTranslator]::FromHtml('#2F547A') } else { $sender.BackColor }
        $brush = New-Object Drawing.SolidBrush($color)
        try { $eventArgs.Graphics.FillRectangle($brush, $eventArgs.Bounds) } finally { $brush.Dispose() }
        if ($selected) {
            $accent = New-Object Drawing.SolidBrush([Drawing.ColorTranslator]::FromHtml('#B6E4F2'))
            try {
                $eventArgs.Graphics.FillRectangle($accent, $eventArgs.Bounds.Left, ($eventArgs.Bounds.Top + 11), 3, ($eventArgs.Bounds.Height - 22))
            } finally { $accent.Dispose() }
        }
        $bounds = New-Object Drawing.Rectangle(($eventArgs.Bounds.Left + 16), $eventArgs.Bounds.Top, ($eventArgs.Bounds.Width - 28), $eventArgs.Bounds.Height)
        $flags = [Windows.Forms.TextFormatFlags]::VerticalCenter -bor [Windows.Forms.TextFormatFlags]::EndEllipsis -bor [Windows.Forms.TextFormatFlags]::NoPrefix
        [Windows.Forms.TextRenderer]::DrawText($eventArgs.Graphics, [string]$sender.Items[$eventArgs.Index], $sender.Font, $bounds, $sender.ForeColor, $flags)
    })
    $items = New-Object 'Collections.Generic.List[object]'
    foreach ($item in $script:accounts.accounts) {
        $items.Add([pscustomobject]@{id=$item.id; name=$item.name})
        $null = $list.Items.Add($item.name)
        if ($item.id -eq $script:accountId) { $list.SelectedIndex = $items.Count - 1 }
    }
    $picker.Controls.Add($list)
    $add = New-AccountActionButton 'Thêm tài khoản'
    $add.SetBounds(24, 354, 210, 40)
    $delete = New-AccountActionButton 'Xóa tài khoản'
    $delete.SetBounds(246, 354, 210, 40)
    $delete.ForeColor = [Drawing.ColorTranslator]::FromHtml('#FFB8C9')
    $choose = New-AccountActionButton 'Chọn' $true
    $choose.SetBounds(210, 410, 108, 40)
    $choose.DialogResult = 'OK'
    $cancel = New-AccountActionButton 'Hủy'
    $cancel.SetBounds(330, 410, 126, 40)
    $cancel.BackColor = $picker.BackColor
    $cancel.DialogResult = 'Cancel'
    foreach ($button in @($add, $delete, $choose, $cancel)) { $picker.Controls.Add($button) }
    $picker.AcceptButton = $choose
    $picker.CancelButton = $cancel
    $delete.Add_Click({
        if ($list.SelectedIndex -lt 0) { return }
        $index = $list.SelectedIndex
        $target = $items[$index]
        if (-not (Confirm-AccountRemoval $picker $target.name)) { return }
        $remaining = @($items | Where-Object { $_.id -ne $target.id })
        if (-not $remaining.Count) {
            $remaining = @([pscustomobject]@{id=[Guid]::NewGuid().ToString('N'); name='Chưa đăng nhập'})
        }
        $active = $script:accountId
        if ($active -eq $target.id) { $active = $remaining[0].id }
        $document = [pscustomobject]@{schema_version=1; active=$active; accounts=$remaining}
        try { Save-Accounts $document } catch {
            [Windows.Forms.MessageBox]::Show($picker, $_.Exception.Message, 'Không xóa được tài khoản') | Out-Null
            return
        }
        $script:accounts = $document
        $script:accountId = $active
        $script:accountData = Get-AccountDirectory $active
        $script:runData = $script:accountData
        $current = @($remaining | Where-Object { $_.id -eq $active })[0]
        $accountLabel.Text = $current.name
        if(Get-Command Update-AccountIdentityDisplay -ErrorAction SilentlyContinue){Update-AccountIdentityDisplay -ReadSaved}
        $log.Clear()
        $status.Text = 'Đã xóa ' + $target.name + ' khỏi danh sách. Tài khoản đang chọn: ' + $current.name + '.'
        if (Get-Command Set-UiState -ErrorAction SilentlyContinue) { Set-UiState 'idle' }
        $items.Clear(); $list.Items.Clear()
        foreach ($item in $remaining) {
            $items.Add($item)
            $null = $list.Items.Add($item.name)
        }
        $list.SelectedIndex = [Math]::Min($index, $items.Count - 1)
    })
    $add.Add_Click({
        $entry = New-Object Windows.Forms.Form
        $entry.Text = 'Thêm tài khoản'
        $entry.ClientSize = New-Object Drawing.Size(480, 224)
        $entry.StartPosition = 'CenterParent'
        $entry.FormBorderStyle = 'FixedDialog'
        $entry.MaximizeBox = $false
        $entry.MinimizeBox = $false
        $entry.Font = New-AccountFont 10
        $entry.BackColor = [Drawing.ColorTranslator]::FromHtml('#172844')
        $entry.ForeColor = [Drawing.ColorTranslator]::FromHtml('#F1F6FF')
        if ('EdgeRewards.UI.WindowTheme' -as [type]) {
            $entry.Add_HandleCreated({ param($sender,$eventArgs) [EdgeRewards.UI.WindowTheme]::Apply($sender) })
        }
        $title = New-Object Windows.Forms.Label
        $title.Text = 'Thêm tài khoản'
        $title.SetBounds(24, 20, 432, 34)
        $title.Font = New-AccountFont 18 $true
        $label = New-Object Windows.Forms.Label
        $label.Text = 'Tên để phân biệt tài khoản (không cần mật khẩu):'
        $label.SetBounds(24, 70, 432, 30)
        $label.ForeColor = [Drawing.ColorTranslator]::FromHtml('#B2C5DE')
        $input = New-Object Windows.Forms.TextBox
        $input.MaxLength = 60
        $input.Font = New-AccountFont 10
        $input.BackColor = [Drawing.ColorTranslator]::FromHtml('#18324F')
        $input.ForeColor = $entry.ForeColor
        $input.BorderStyle = 'None'
        $input.AutoSize = $false
        $input.SetBounds(24, 108, 432, 28)
        $ok = New-AccountActionButton 'Thêm' $true
        $ok.SetBounds(316, 166, 140, 40)
        $ok.DialogResult = 'OK'
        $entry.Controls.AddRange(@($title,$label,$input,$ok))
        $entry.AcceptButton = $ok
        try {
            if ($entry.ShowDialog($picker) -eq 'OK') {
                $name = $input.Text.Trim()
                if (-not $name -or @($items | Where-Object { $_.name -eq $name }).Count) {
                    [Windows.Forms.MessageBox]::Show('Nhập tên mới, không để trống hoặc trùng tên.', 'Tài khoản') | Out-Null
                    return
                }
                $items.Add([pscustomobject]@{id=[Guid]::NewGuid().ToString('N'); name=$name})
                $null = $list.Items.Add($name)
                $list.SelectedIndex = $items.Count - 1
            }
        } finally { $entry.Dispose() }
    })
    try {
        if ($picker.ShowDialog($form) -ne 'OK' -or $list.SelectedIndex -lt 0) { return }
        $selected = $items[$list.SelectedIndex]
        $document = [pscustomobject]@{schema_version=1; active=$selected.id; accounts=@($items.ToArray())}
        Save-Accounts $document
        $script:accounts = $document
        $script:accountId = $selected.id
        $script:accountData = Get-AccountDirectory $selected.id
        $accountLabel.Text = $selected.name
        if(Get-Command Update-AccountIdentityDisplay -ErrorAction SilentlyContinue){Update-AccountIdentityDisplay -ReadSaved}
        $log.Clear()
        if (Get-Command Set-UiState -ErrorAction SilentlyContinue) { Set-UiState 'idle' }
        $status.Text = 'Đã chọn ' + $selected.name + '. Bấm Bắt đầu khi sẵn sàng.'
        $status.Text = 'Mở đăng nhập cho ' + $selected.name + '. App tự lưu phiên khi đăng nhập xong.'
        Start-Worker $true $true
    } finally { $picker.Dispose() }
}
