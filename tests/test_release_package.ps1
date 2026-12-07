$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$workspace=Split-Path -Parent $PSScriptRoot
$builder=Join-Path $workspace 'scripts\build-release.ps1'
$fixture=Join-Path $workspace ('data\release-package-test-'+[Guid]::NewGuid().ToString('N'))
$source=Join-Path $fixture 'source'
$null=New-Item -ItemType Directory -Path $source -Force
$utf8=New-Object Text.UTF8Encoding($false)
function Assert-Package($condition,[string]$message){if(-not $condition){throw $message}}
function Write-Fixture([string]$relative,[string]$text){
    $path=Join-Path $source $relative
    $null=New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force
    [IO.File]::WriteAllText($path,$text,$utf8)
}
function Read-Entry($zip,[string]$name){
    $entry=$zip.GetEntry($name)
    if(-not $entry){throw ('Missing ZIP entry: '+$name)}
    $stream=$entry.Open();$memory=New-Object IO.MemoryStream
    try{$stream.CopyTo($memory);return ,$memory.ToArray()}finally{$stream.Dispose();$memory.Dispose()}
}
function Byte-Hash([byte[]]$bytes){
    $hash=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}
    finally{$hash.Dispose()}
}
function Assert-Rejected([scriptblock]$action,[string]$message){
    $rejected=$false
    try{& $action|Out-Null}catch{$rejected=$true}
    Assert-Package $rejected $message
}
try{
    Write-Fixture 'Edge Rewards.exe' 'launcher fixture - never executed'
    Write-Fixture 'app\app.ps1' 'Write-Output app'
    Write-Fixture 'app\worker.py' 'print("worker")'
    Write-Fixture 'app\ui\Controls.cs' '// source'
    Write-Fixture 'app\version.json' '{"version":"9.9.9"}'
    Write-Fixture 'assets\fonts\OFL.txt' 'license fixture'
    foreach($path in @('scripts\README.md','assets\README.md','assets\fonts\README.md')){
        Write-Fixture $path 'DEVELOPER-GUIDE-MUST-NOT-SHIP'
    }
    Write-Fixture 'assets\font.ttf' 'font fixture'
    foreach($name in @('launch.ps1','setup.ps1','configure-runtime.ps1','update-core.ps1','apply-update.ps1')){
        Write-Fixture ('scripts\'+$name) '# script fixture'
    }
    Write-Fixture 'config\queries.txt' 'default query'
    Write-Fixture 'config\updates.json' '{"provider":"github","repository":"old/repo"}'
    foreach($path in @('data\accounts.json','.runtime\cookies.txt','tests\private.ps1',
        '.git\config','scripts\diagnostics\account-dump.ps1','app\__pycache__\x.pyc',
        'app\debug.log','app\private.json','assets\secret.json','config\accounts.json')){
        Write-Fixture $path 'PRIVATE-SENTINEL-MUST-NOT-SHIP'
    }
    $result=& $builder -Version '1.2.3' -Repository 'owner/edge-rewards' -SourceRoot $source -Notes "Line one`nLine two"
    Assert-Package (Test-Path -LiteralPath $result.Archive) 'Package archive was not created.'
    $actualHash=(Get-FileHash -LiteralPath $result.Archive -Algorithm SHA256).Hash.ToLowerInvariant()
    Assert-Package ($result.Sha256 -eq $actualHash) 'ZIP hash does not match the result.'
    Assert-Package (([IO.File]::ReadAllText($result.Archive+'.sha256')).Trim() -eq $actualHash) 'ZIP hash sidecar differs.'
    $latest=[IO.File]::ReadAllText($result.LatestManifest)|ConvertFrom-Json
    Assert-Package ($latest.version -eq '1.2.3' -and $latest.sha256 -eq $actualHash) 'Latest metadata version/hash mismatch.'
    Assert-Package ($latest.download_url -eq 'https://github.com/owner/edge-rewards/releases/download/v1.2.3/EdgeRewards-update.zip') 'GitHub download URL is incorrect.'
    Assert-Package ($latest.notes -eq "Line one`nLine two") 'Multiline release notes changed.'
    $zip=[IO.Compression.ZipFile]::OpenRead($result.Archive)
    try{
        $manifest=$utf8.GetString((Read-Entry $zip 'release.json'))|ConvertFrom-Json
        Assert-Package ($manifest.version -eq '1.2.3') 'Package manifest version mismatch.'
        Assert-Package ($manifest.files.Count -eq ($zip.Entries.Count-1)) 'Unlisted files exist in the archive.'
        foreach($entry in $zip.Entries){
            Assert-Package ($entry.FullName -notmatch '(^|/)(data|\.runtime|\.git|tests|diagnostics|__pycache__)(/|$)') ('Private directory shipped: '+$entry.FullName)
            Assert-Package ($entry.FullName -notmatch '(^|/)README\.md$' -and $entry.FullName -ne 'HUONG DAN.txt') ('Guide shipped: '+$entry.FullName)
            $bytes=Read-Entry $zip $entry.FullName
            Assert-Package (-not $utf8.GetString($bytes).Contains('PRIVATE-SENTINEL-MUST-NOT-SHIP')) 'A private fixture was included.'
            if($entry.FullName -ne 'release.json'){
                $listed=@($manifest.files|Where-Object{$_.path -ceq $entry.FullName})
                Assert-Package ($listed.Count -eq 1 -and $listed[0].sha256 -eq (Byte-Hash $bytes)) ('Payload hash mismatch: '+$entry.FullName)
            }
        }
        $version=$utf8.GetString((Read-Entry $zip 'app/version.json'))|ConvertFrom-Json
        Assert-Package ($version.version -eq '1.2.3') 'Version metadata was not injected.'
        $channel=$utf8.GetString((Read-Entry $zip 'config/updates.json'))|ConvertFrom-Json
        Assert-Package ($channel.repository -eq 'owner/edge-rewards') 'Release channel was not injected.'
        Assert-Package ($null -ne $zip.GetEntry('assets/fonts/OFL.txt')) 'Font license was omitted.'
    }finally{$zip.Dispose()}
    Assert-Package (([IO.File]::ReadAllText((Join-Path $source 'app\version.json'))|ConvertFrom-Json).version -eq '9.9.9') 'Builder changed source version.'
    Assert-Package (([IO.File]::ReadAllText((Join-Path $source 'config\updates.json'))|ConvertFrom-Json).repository -eq 'old/repo') 'Builder changed source configuration.'
    Assert-Package (Test-Path -LiteralPath (Join-Path $source 'scripts\README.md')) 'Builder deleted developer documentation.'
    # Older source trees may still contain the guide; it must not reappear in a release.
    Write-Fixture 'HUONG DAN.txt' 'OLD-GUIDE-MUST-NOT-SHIP'
    $custom=& $builder -Version '1.2.4' -DownloadUrl 'https://updates.example.org/EdgeRewards-update.zip' -SourceRoot $source
    $customLatest=[IO.File]::ReadAllText($custom.LatestManifest)|ConvertFrom-Json
    Assert-Package ($customLatest.download_url -eq 'https://updates.example.org/EdgeRewards-update.zip') 'Custom HTTPS channel failed.'
    $customZip=[IO.Compression.ZipFile]::OpenRead($custom.Archive)
    try{Assert-Package ($null -eq $customZip.GetEntry('HUONG DAN.txt')) 'Legacy guide was added to a release.'}finally{$customZip.Dispose()}
    $packageOnly=& $builder -Version '1.2.5' -PackageOnly -SourceRoot $source
    Assert-Package ($null -eq $packageOnly.LatestManifest -and -not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $packageOnly.Archive) 'latest.json'))) 'Package-only mode invented an update URL.'
    Assert-Rejected {& $builder -Version '1.2.6' -DownloadUrl 'http://example.org/file.zip' -SourceRoot $source} 'Non-HTTPS update URL was accepted.'
    Assert-Rejected {& $builder -Version '../bad' -PackageOnly -SourceRoot $source} 'Unsafe version was accepted.'
    Assert-Rejected {& $builder -Version '1.2.3.4' -PackageOnly -SourceRoot $source} 'Unsupported four-component version was accepted.'
    Assert-Rejected {& $builder -Version '1.2.6' -Repository '../bad' -SourceRoot $source} 'Unsafe repository name was accepted.'
    Assert-Rejected {& $builder -Version '1.2.6' -SourceRoot $source} 'Unconfigured download URL was accepted.'
    $rebuilt=& $builder -Version '1.2.3' -Repository 'owner/edge-rewards' -SourceRoot $source
    Assert-Package (Test-Path -LiteralPath $rebuilt.Archive) 'Rebuilding the same generated release artifact failed.'
    Write-Output 'Release package: allowlisted files, no bundled guides, preserved font license, private-data exclusion, hashes, source preservation, version/channel injection and URLs passed.'
}finally{
    $resolved=[IO.Path]::GetFullPath($fixture)
    $prefix=[IO.Path]::GetFullPath((Join-Path $workspace 'data'))+'\release-package-test-'
    if(-not $resolved.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid package-test cleanup path.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
