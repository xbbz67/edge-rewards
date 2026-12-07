function Assert-UpdateHttpsUrl([string]$value) {
    $uri=$null
    if(-not [Uri]::TryCreate($value,[UriKind]::Absolute,[ref]$uri) -or
       $uri.Scheme -ne 'https' -or $uri.UserInfo -or $uri.Fragment){throw 'Invalid HTTPS update URL.'}
    return $uri
}
function Get-UpdateJson([string]$url){
    $null=Assert-UpdateHttpsUrl $url
    [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
    return Invoke-RestMethod -Uri $url -TimeoutSec 20 -Headers @{'User-Agent'='EdgeRewards-Updater';Accept='application/json'}
}
function Test-UpdateConfiguration($config){
    if($config.provider -eq 'github'){
        if(-not $config.repository){return $false}
        if($config.repository -notmatch '^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+$' -or $config.repository -match '(^|/)\.{1,2}(/|$)'){
            throw 'Invalid GitHub repository.'
        }
        return $true
    }
    if($config.provider -eq 'https'){
        if(-not $config.manifest_url){return $false}
        $null=Assert-UpdateHttpsUrl $config.manifest_url
        return $true
    }
    throw 'Unknown update provider.'
}
function ConvertTo-UpdateVersion([string]$value){
    if($value -notmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$'){throw 'Invalid stable update version.'}
    return [Version]$value
}
function Confirm-UpdateMetadata($manifest,$config,[string]$releaseTag=''){
    if(-not (Test-UpdateConfiguration $config)){throw 'Update source is not configured.'}
    $version=ConvertTo-UpdateVersion ([string]$manifest.version)
    $download=Assert-UpdateHttpsUrl ([string]$manifest.download_url)
    if($manifest.sha256 -notmatch '^[A-Fa-f0-9]{64}$'){throw 'Missing update checksum.'}
    if($config.provider -eq 'github'){
        if(-not $releaseTag -or $manifest.version -ne ($releaseTag -replace '^v','')){throw 'Release tag does not match manifest version.'}
        $prefix='/'+$config.repository+'/releases/download/'+$releaseTag+'/'
        $expected=$prefix+'EdgeRewards-update.zip'
        if($download.Host -ne 'github.com' -or -not $download.IsDefaultPort -or
           -not $download.AbsolutePath.Equals($expected,[StringComparison]::OrdinalIgnoreCase) -or $download.Query){throw 'Unexpected GitHub package URL.'}
    }else{
        $source=Assert-UpdateHttpsUrl ([string]$config.manifest_url)
        if($download.Authority -ne $source.Authority){throw 'Package must be hosted on the configured update server.'}
    }
    $notes=[string]$manifest.notes
    if($notes.Length -gt 4000){$notes=$notes.Substring(0,4000)}
    return [pscustomobject]@{version=$version.ToString();download_url=$download.AbsoluteUri;sha256=([string]$manifest.sha256).ToLowerInvariant();notes=$notes}
}
function Get-AvailableAppUpdate([string]$Root){
    $current=Get-AppVersion $Root
    $path=Join-Path $Root 'config\updates.json'
    if(-not (Test-Path -LiteralPath $path)){return [pscustomobject]@{status='unconfigured';current_version=[string]$current}}
    $config=[IO.File]::ReadAllText($path)|ConvertFrom-Json
    if(-not (Test-UpdateConfiguration $config)){return [pscustomobject]@{status='unconfigured';current_version=[string]$current}}
    if($config.provider -eq 'github'){
        $release=Get-UpdateJson ('https://api.github.com/repos/'+$config.repository+'/releases/latest')
        if($release.draft -or $release.prerelease){throw 'Release is not stable.'}
        $null=ConvertTo-UpdateVersion (([string]$release.tag_name) -replace '^v','')
        $asset=@($release.assets|Where-Object{$_.name -eq 'latest.json'})
        if($asset.Count -ne 1){throw 'Release must contain one latest.json asset.'}
        $assetUrl=Assert-UpdateHttpsUrl ([string]$asset[0].browser_download_url)
        $prefix='/'+$config.repository+'/releases/download/'+$release.tag_name+'/'
        $expected=$prefix+'latest.json'
        if($assetUrl.Host -ne 'github.com' -or -not $assetUrl.IsDefaultPort -or
           -not $assetUrl.AbsolutePath.Equals($expected,[StringComparison]::OrdinalIgnoreCase) -or $assetUrl.Query){throw 'Unexpected release metadata URL.'}
        $metadata=Confirm-UpdateMetadata (Get-UpdateJson $assetUrl.AbsoluteUri) $config $release.tag_name
    }else{
        $metadata=Confirm-UpdateMetadata (Get-UpdateJson $config.manifest_url) $config
    }
    $status=if((ConvertTo-UpdateVersion $metadata.version) -gt (ConvertTo-UpdateVersion ([string]$current))){'available'}else{'current'}
    return [pscustomobject]@{status=$status;current_version=[string]$current;update=$metadata}
}
