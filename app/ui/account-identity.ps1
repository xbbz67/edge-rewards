function Update-AccountIdentityDisplay($identity=$null, [switch]$ReadSaved) {
    $profile=@($script:accounts.accounts | Where-Object {$_.id -eq $script:accountId})[0]
    if($ReadSaved){
        $directory=Join-Path $root 'data'
        if($script:accountId -ne 'default'){$directory=Join-Path $directory ('accounts\'+$script:accountId)}
        $identity=$null
        $path=Join-Path $directory 'identity.json'
        try{
            if(Test-Path -LiteralPath $path){
                $saved=[IO.File]::ReadAllText($path)|ConvertFrom-Json
                if($saved.profile_id -eq $script:accountId -and $saved.status -eq 'verified'){$identity=$saved}
            }
        }catch{}
    }elseif($identity -and $identity.profile_id -ne $script:accountId){return}
    $accountLabel.Text=$profile.name
    $accountEmail.Text='Chưa xác định email Microsoft'
    $accountProfile.Text='Hồ sơ: '+$profile.name
    $identityStatus.Text='Bấm Đăng nhập để nhận diện tài khoản.'
    if($identity -and $identity.status -eq 'verified'){
        if($identity.name){$accountLabel.Text=[string]$identity.name}
        if($identity.email){
            $accountEmail.Text=[string]$identity.email
            if(-not $identity.name){$accountLabel.Text='Tài khoản Microsoft'}
        }
        $identityStatus.Text=if($ReadSaved){'Đã lưu từ lần đăng nhập trước'}else{'Đã xác nhận trong phiên hiện tại'}
    }elseif($identity -and $identity.status -eq 'signed_out'){
        $identityStatus.Text='Đang chờ đăng nhập Microsoft'
    }elseif($identity -and $identity.status -eq 'unknown'){
        $identityStatus.Text='Đã đăng nhập; chưa đọc được tên/email.'
    }
    if(Get-Command Request-AppAppearance -ErrorAction SilentlyContinue){Request-AppAppearance}
}
