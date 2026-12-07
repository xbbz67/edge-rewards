$ErrorActionPreference='Stop'
$workspaceRoot=Split-Path -Parent $PSScriptRoot
. (Join-Path $workspaceRoot 'scripts\update-core.ps1')
. (Join-Path $workspaceRoot 'scripts\update-source.ps1')
$fixture=Join-Path $workspaceRoot ('data\update-source-test-'+[Guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path (Join-Path $fixture 'app'),(Join-Path $fixture 'config') -Force
function Assert-Source($condition,[string]$message){if(-not $condition){throw $message}}
function Assert-Rejected([scriptblock]$action,[string]$message){
    $rejected=$false;try{& $action|Out-Null}catch{$rejected=$true};Assert-Source $rejected $message
}
function Write-Config($value){[IO.File]::WriteAllText((Join-Path $fixture 'config\updates.json'),($value|ConvertTo-Json))}
function New-Metadata([string]$version='1.1.0',[string]$url='https://github.com/Example/Rewards/releases/download/v1.1.0/EdgeRewards-update.zip'){
    return [pscustomobject]@{version=$version;download_url=$url;sha256=('a'*64);notes='Test release'}
}
function Reset-Source {
    $script:requests=New-Object 'Collections.Generic.List[string]'
    $script:manifest=New-Metadata
    $script:release=[pscustomobject]@{tag_name='v1.1.0';draft=$false;prerelease=$false;assets=@([pscustomobject]@{name='latest.json';browser_download_url='https://github.com/Example/Rewards/releases/download/v1.1.0/latest.json'})}
}
# Exercise provider validation without relying on external services or credentials.
function Get-UpdateJson([string]$url){
    $script:requests.Add($url)
    if($url.StartsWith('https://api.github.com/')){return $script:release}
    return $script:manifest
}
try{
    [IO.File]::WriteAllText((Join-Path $fixture 'app\version.json'),'{"version":"1.0.0"}')
    Reset-Source
    $result=Get-AvailableAppUpdate $fixture
    Assert-Source ($result.status -eq 'unconfigured' -and $script:requests.Count -eq 0) 'Missing source made a network request.'
    Write-Config @{provider='github';repository=''}
    $result=Get-AvailableAppUpdate $fixture
    Assert-Source ($result.status -eq 'unconfigured' -and $script:requests.Count -eq 0) 'Empty source made a network request.'

    $github=[pscustomobject]@{provider='github';repository='example/rewards'}
    Write-Config $github
    $result=Get-AvailableAppUpdate $fixture
    Assert-Source ($result.status -eq 'available' -and $result.update.version -eq '1.1.0') 'Valid mixed-case repository was rejected.'
    Assert-Source ($script:requests.Count -eq 2) 'GitHub release and metadata were not both checked.'
    [IO.File]::WriteAllText((Join-Path $fixture 'app\version.json'),'{"version":"1.1.0"}')
    Assert-Source ((Get-AvailableAppUpdate $fixture).status -eq 'current') 'Same release was offered again.'
    [IO.File]::WriteAllText((Join-Path $fixture 'app\version.json'),'{"version":"2.0.0"}')
    Assert-Source ((Get-AvailableAppUpdate $fixture).status -eq 'current') 'Older release was offered.'
    [IO.File]::WriteAllText((Join-Path $fixture 'app\version.json'),'{"version":"1.0.0"}')

    $script:release.prerelease=$true
    Assert-Rejected {Get-AvailableAppUpdate $fixture} 'Prerelease was accepted.'
    Reset-Source; $script:release.draft=$true
    Assert-Rejected {Get-AvailableAppUpdate $fixture} 'Draft release was accepted.'
    Reset-Source; $script:release.assets=@()
    Assert-Rejected {Get-AvailableAppUpdate $fixture} 'Missing metadata asset was accepted.'
    Reset-Source; $script:release.assets=@($script:release.assets[0],$script:release.assets[0])
    Assert-Rejected {Get-AvailableAppUpdate $fixture} 'Duplicate metadata assets were accepted.'
    foreach($url in @('http://github.com/example/rewards/releases/download/v1.1.0/latest.json','https://example.org/latest.json','https://github.com/example/other/releases/download/v1.1.0/latest.json','https://github.com/example/rewards/releases/download/v1.1.0/other.json','https://github.com:444/example/rewards/releases/download/v1.1.0/latest.json')){
        Reset-Source; $script:release.assets[0].browser_download_url=$url
        Assert-Rejected {Get-AvailableAppUpdate $fixture} ('Untrusted metadata URL was accepted: '+$url)
    }
    foreach($url in @('http://github.com/example/rewards/releases/download/v1.1.0/EdgeRewards-update.zip','https://github.com/other/rewards/releases/download/v1.1.0/EdgeRewards-update.zip','https://github.com/example/rewards/releases/download/v1.1.0/sub/EdgeRewards-update.zip','https://github.com/example/rewards/releases/download/v1.1.0/EdgeRewards-update.zip?token=abc','https://github.com:444/example/rewards/releases/download/v1.1.0/EdgeRewards-update.zip')){
        Assert-Rejected {Confirm-UpdateMetadata (New-Metadata '1.1.0' $url) $github 'v1.1.0'} ('Untrusted package URL was accepted: '+$url)
    }
    Assert-Rejected {Confirm-UpdateMetadata (New-Metadata '1.2.0') $github 'v1.1.0'} 'Mismatched tag/version was accepted.'
    $bad=New-Metadata; $bad.sha256='bad'
    Assert-Rejected {Confirm-UpdateMetadata $bad $github 'v1.1.0'} 'Missing package hash was accepted.'
    foreach($version in @('1.0','1.0.0.0','01.2.3','1.2.3-beta','latest')){
        Assert-Rejected {ConvertTo-UpdateVersion $version} ('Invalid version accepted: '+$version)
        Assert-Rejected {ConvertTo-AppVersion $version} ('Core version accepted: '+$version)
    }
    foreach($repository in @('../repo','owner/..','owner/repo/extra','_owner/repo','https://github.com/owner/repo')){
        Assert-Rejected {Test-UpdateConfiguration ([pscustomobject]@{provider='github';repository=$repository})} ('Invalid repository accepted: '+$repository)
    }
    Assert-Rejected {Confirm-UpdateMetadata (New-Metadata) ([pscustomobject]@{provider='github';repository=''}) 'v1.1.0'} 'Unconfigured source accepted metadata.'

    Reset-Source
    $https=[pscustomobject]@{provider='https';manifest_url='https://updates.example.org/latest.json'}
    Write-Config $https
    $script:manifest=New-Metadata '1.1.0' 'https://updates.example.org/releases/1.1.0.zip'
    $script:manifest.notes='x'*5000
    $result=Get-AvailableAppUpdate $fixture
    Assert-Source ($result.status -eq 'available' -and $result.update.notes.Length -eq 4000) 'HTTPS provider or bounded notes failed.'
    Assert-Rejected {Confirm-UpdateMetadata (New-Metadata '1.1.0' 'https://other.example.org/app.zip') $https} 'Different package host was accepted.'
    foreach($url in @('http://updates.example.org/latest.json','https://user:password@updates.example.org/latest.json','https://updates.example.org/latest.json#fragment','not-a-url')){
        Assert-Rejected {Assert-UpdateHttpsUrl $url} ('Invalid source URL was accepted: '+$url)
    }
    Write-Output 'Update sources: unconfigured/offline, GitHub and HTTPS, mixed-case repository, stable versions, no downgrades, trusted URLs and checksum metadata passed.'
}finally{
    $resolved=[IO.Path]::GetFullPath($fixture)
    $allowed=[IO.Path]::GetFullPath((Join-Path $workspaceRoot 'data'))+'\update-source-test-'
    if(-not $resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid source test cleanup target.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
