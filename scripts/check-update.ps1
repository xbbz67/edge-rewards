param([Parameter(Mandatory=$true)][string]$Root,[Parameter(Mandatory=$true)][string]$ResultPath,[switch]$Download,[string]$MetadataPath)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'update-core.ps1')
. (Join-Path $PSScriptRoot 'update-source.ps1')
$result=$null
try{
    $Root=[IO.Path]::GetFullPath($Root)
    if(-not $Download){$result=Get-AvailableAppUpdate $Root}
    else{
        $prior=[IO.File]::ReadAllText($MetadataPath)|ConvertFrom-Json
        if($prior.status -ne 'available'){throw 'No available release to download.'}
        $config=[IO.File]::ReadAllText((Join-Path $Root 'config\updates.json'))|ConvertFrom-Json
        if(-not (Test-UpdateConfiguration $config)){throw 'Update source is not configured.'}
        $tag=if($config.provider -eq 'github'){'v'+$prior.update.version}else{''}
        # Preserve the exact trusted tag path, including releases without a leading v.
        if($config.provider -eq 'github'){
            $url=Assert-UpdateHttpsUrl $prior.update.download_url
            $tag=($url.AbsolutePath -split '/')[5]
        }
        $metadata=Confirm-UpdateMetadata $prior.update $config $tag
        if((ConvertTo-UpdateVersion $metadata.version) -le (ConvertTo-UpdateVersion ([string](Get-AppVersion $Root)))){throw 'Update is no longer newer.'}
        $job=Join-Path $Root ('.updates\job-'+[Guid]::NewGuid().ToString('N'))
        Assert-NoUpdateReparse $Root $job
        $null=New-Item -ItemType Directory -Path $job
        $archive=Join-Path $job 'package.zip'
        [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri $metadata.download_url -OutFile $archive -TimeoutSec 120 -Headers @{'User-Agent'='EdgeRewards-Updater'}
        if((Get-Item -LiteralPath $archive).Length -gt 268435456){throw 'Update archive is too large.'}
        $stage=Join-Path $job 'payload'
        $expanded=Expand-ValidatedUpdate $archive $metadata.sha256 $stage
        if([string]$expanded.Version -ne $metadata.version){throw 'Downloaded version differs from the release.'}
        $result=[pscustomobject]@{status='ready';version=$metadata.version;stage_directory=$stage}
    }
}catch{
    $phase=if($Download){'download'}else{'check'}
    $result=[pscustomobject]@{status='error';phase=$phase}
    $log=Join-Path $Root 'data\update-check.log'
    $null=New-Item -ItemType Directory -Path (Split-Path -Parent $log) -Force
    [IO.File]::WriteAllText($log,($_|Out-String),(New-Object Text.UTF8Encoding($true)))
}
$null=New-Item -ItemType Directory -Path (Split-Path -Parent $ResultPath) -Force
$temporary=$ResultPath+'.tmp'
[IO.File]::WriteAllText($temporary,($result|ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding($true)))
Move-Item -LiteralPath $temporary -Destination $ResultPath -Force
