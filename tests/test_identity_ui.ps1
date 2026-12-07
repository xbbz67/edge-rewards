$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
$workspaceRoot=Split-Path -Parent $PSScriptRoot
. (Join-Path $workspaceRoot 'app\ui\account-identity.ps1')
$root=Join-Path $workspaceRoot ('data\identity-ui-test-'+[Guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path (Join-Path $root 'data')
$script:accountId='default'
$script:accounts=[pscustomobject]@{accounts=@([pscustomobject]@{id='default';name='My profile'},[pscustomobject]@{id=('a'*32);name='Second'})}
$accountLabel=New-Object Windows.Forms.Label
$accountEmail=New-Object Windows.Forms.Label
$accountProfile=New-Object Windows.Forms.Label
$identityStatus=New-Object Windows.Forms.Label
try{
    Update-AccountIdentityDisplay -ReadSaved
    if($accountLabel.Text -ne 'My profile' -or $accountEmail.Text -like '*@*'){throw 'Missing identity was presented as known.'}
    $identity=[pscustomobject]@{profile_id='default';name='Test User';email='test@example.org';status='verified'}
    [IO.File]::WriteAllText((Join-Path $root 'data\identity.json'),($identity|ConvertTo-Json))
    Update-AccountIdentityDisplay -ReadSaved
    if($accountLabel.Text -ne 'Test User' -or $accountEmail.Text -ne 'test@example.org' -or $identityStatus.Text -notlike '*trước'){throw 'Cached identity was not labelled as saved.'}
    Update-AccountIdentityDisplay $identity
    if($identityStatus.Text -notlike '*hiện tại'){throw 'Fresh identity did not update status.'}
    $script:accountId='a'*32
    Update-AccountIdentityDisplay -ReadSaved
    Update-AccountIdentityDisplay $identity
    if($accountLabel.Text -ne 'Second' -or $accountEmail.Text -like '*@*'){throw 'Identity from the previous profile leaked into the new account.'}
    Update-AccountIdentityDisplay ([pscustomobject]@{profile_id=$script:accountId;status='signed_out'})
    if($identityStatus.Text -notlike '*chờ*'){throw 'Signed-out identity was not cleared.'}
    Write-Output 'Identity UI: unknown, saved, confirmed, profile isolation and sign-out passed.'
}finally{
    foreach($control in @($accountLabel,$accountEmail,$accountProfile,$identityStatus)){$control.Dispose()}
    $resolved=[IO.Path]::GetFullPath($root)
    $prefix=[IO.Path]::GetFullPath((Join-Path $workspaceRoot 'data'))+'\identity-ui-test-'
    if(-not $resolved.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe test cleanup path.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
