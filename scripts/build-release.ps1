param(
    [Parameter(Mandatory=$true)][string]$Version,
    [string]$Repository,
    [string]$DownloadUrl,
    [string]$Notes='',
    [string]$SourceRoot,
    [string]$OutputDirectory,
    [switch]$PackageOnly
)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

if($Version -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'){
    throw 'Use a stable numeric version such as 1.0.1.'
}
$null=[Version]::Parse($Version)
if($Repository -and ($Repository -notmatch '^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+$' -or ($Repository.Split('/')[1] -in @('.','..')))){
    throw 'Repository must be a GitHub owner/repository name.'
}
if(-not $SourceRoot){$SourceRoot=Split-Path -Parent $PSScriptRoot}
$SourceRoot=[IO.Path]::GetFullPath($SourceRoot)
if(-not (Test-Path -LiteralPath $SourceRoot -PathType Container)){throw 'Source root does not exist.'}
if(-not $OutputDirectory){$OutputDirectory=Join-Path $SourceRoot ('dist\'+$Version)}
$OutputDirectory=[IO.Path]::GetFullPath($OutputDirectory)
$archiveName='EdgeRewards-update.zip'
if(-not $DownloadUrl -and $Repository){
    $DownloadUrl='https://github.com/'+$Repository+'/releases/download/v'+$Version+'/'+$archiveName
}
if($DownloadUrl){
    $uri=$null
    if(-not [Uri]::TryCreate($DownloadUrl,[UriKind]::Absolute,[ref]$uri) -or $uri.Scheme -ne 'https' -or $uri.UserInfo -or $uri.Fragment){
        throw 'DownloadUrl must be an absolute HTTPS URL without credentials or fragment.'
    }
}elseif(-not $PackageOnly){
    throw 'Specify -Repository or -DownloadUrl for latest.json, or use -PackageOnly while hosting is not configured.'
}

$utf8=New-Object Text.UTF8Encoding($false)
$payload=New-Object 'Collections.Generic.SortedDictionary[string,byte[]]' ([StringComparer]::Ordinal)
$seen=New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$script:packagePayloadBytes=0L
function Add-Payload([string]$relative,[byte[]]$bytes){
    $relative=$relative.Replace('\','/')
    if(-not $seen.Add($relative)){throw ('Duplicate or case-conflicting payload path: '+$relative)}
    $script:packagePayloadBytes+=$bytes.LongLength
    if($payload.Count -ge 5000 -or $script:packagePayloadBytes -gt 100MB){throw 'Release exceeds the supported package size.'}
    $payload.Add($relative,$bytes)
}
function Add-SourceFile([string]$relative){
    $path=Join-Path $SourceRoot $relative
    if(-not (Test-Path -LiteralPath $path -PathType Leaf)){throw ('Required release file is missing: '+$relative)}
    if((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw ('Refusing linked release file: '+$relative)}
    Add-Payload $relative ([IO.File]::ReadAllBytes($path))
}
function Add-SourceTree([string]$relative,[string[]]$extensions){
    $path=Join-Path $SourceRoot $relative
    if(-not (Test-Path -LiteralPath $path -PathType Container)){return}
    if((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw ('Refusing linked release directory: '+$relative)}
    foreach($item in @(Get-ChildItem -LiteralPath $path -Force|Sort-Object Name)){
        if($item.Name -in @('__pycache__','.git','.runtime','data','dist','tests','diagnostics')){continue}
        if(-not $item.PSIsContainer -and $item.Name -ieq 'README.md'){continue}
        $child=($relative+'/'+$item.Name).Replace('\','/')
        if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw ('Refusing linked release content: '+$child)}
        if($item.PSIsContainer){Add-SourceTree $child $extensions}
        elseif($item.Extension.ToLowerInvariant() -in $extensions){
            Add-Payload $child ([IO.File]::ReadAllBytes($item.FullName))
        }
    }
}
function Get-BytesHash([byte[]]$bytes){
    $hash=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}
    finally{$hash.Dispose()}
}

Add-SourceFile 'Edge Rewards.exe'
foreach($required in @('app\app.ps1','scripts\launch.ps1','scripts\setup.ps1','scripts\configure-runtime.ps1')){
    if(-not (Test-Path -LiteralPath (Join-Path $SourceRoot $required) -PathType Leaf)){throw ('Required app component is missing: '+$required)}
}
Add-SourceTree 'app' @('.py','.ps1','.cs')
Add-SourceTree 'assets' @('.jpg','.jpeg','.png','.ico','.bmp','.ttf','.otf','.txt','.md')
Add-SourceTree 'scripts' @('.ps1','.cmd','.cs','.md')
Add-Payload 'app/version.json' ($utf8.GetBytes((@{version=$Version}|ConvertTo-Json -Compress)))
if(Test-Path -LiteralPath (Join-Path $SourceRoot 'config\queries.txt') -PathType Leaf){Add-SourceFile 'config\queries.txt'}
if($Repository){
    Add-Payload 'config/updates.json' ($utf8.GetBytes((@{provider='github';repository=$Repository}|ConvertTo-Json -Compress)))
}elseif(Test-Path -LiteralPath (Join-Path $SourceRoot 'config\updates.json') -PathType Leaf){
    Add-SourceFile 'config\updates.json'
}
$files=@(foreach($entry in $payload.GetEnumerator()){
    [ordered]@{path=$entry.Key;sha256=(Get-BytesHash $entry.Value)}
})
$release=[ordered]@{version=$Version;files=$files}
$releaseBytes=$utf8.GetBytes(($release|ConvertTo-Json -Depth 6 -Compress))
$null=New-Item -ItemType Directory -Path $OutputDirectory -Force
$archivePath=Join-Path $OutputDirectory $archiveName
$temporaryPath=Join-Path $OutputDirectory ($archiveName+'.'+[Guid]::NewGuid().ToString('N')+'.tmp')
$stream=$null;$zip=$null
try{
    $stream=[IO.File]::Open($temporaryPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $zip=New-Object IO.Compression.ZipArchive($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
    foreach($item in $payload.GetEnumerator()){
        $entry=$zip.CreateEntry($item.Key,[IO.Compression.CompressionLevel]::Optimal)
        $entryStream=$entry.Open()
        try{$entryStream.Write($item.Value,0,$item.Value.Length)}finally{$entryStream.Dispose()}
    }
    $entry=$zip.CreateEntry('release.json',[IO.Compression.CompressionLevel]::Optimal)
    $entryStream=$entry.Open()
    try{$entryStream.Write($releaseBytes,0,$releaseBytes.Length)}finally{$entryStream.Dispose()}
    $zip.Dispose();$zip=$null;$stream=$null
    # Replace only generated artifacts; never delete or move the source app tree.
    if(Test-Path -LiteralPath $archivePath){
        # Windows PowerShell converts a null string argument to an invalid empty
        # backup path; use a concrete, generated backup for the atomic replace.
        $backupPath=Join-Path $OutputDirectory ($archiveName+'.'+[Guid]::NewGuid().ToString('N')+'.bak')
        [IO.File]::Replace($temporaryPath,$archivePath,$backupPath)
        Remove-Item -LiteralPath $backupPath -Force
    }
    else{[IO.File]::Move($temporaryPath,$archivePath)}
}finally{
    if($zip){$zip.Dispose()}elseif($stream){$stream.Dispose()}
    if(Test-Path -LiteralPath $temporaryPath){Remove-Item -LiteralPath $temporaryPath -Force}
}
$sha256=(Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText((Join-Path $OutputDirectory ($archiveName+'.sha256')),$sha256+"`r`n",$utf8)
$latestPath=Join-Path $OutputDirectory 'latest.json'
if(-not $PackageOnly){
    $latest=[ordered]@{version=$Version;download_url=$DownloadUrl;sha256=$sha256;notes=$Notes}
    [IO.File]::WriteAllText($latestPath,($latest|ConvertTo-Json -Depth 4),$utf8)
}
elseif(Test-Path -LiteralPath $latestPath){Remove-Item -LiteralPath $latestPath -Force}
[pscustomobject]@{Version=$Version;Archive=$archivePath;Sha256=$sha256;Files=$payload.Count;
    LatestManifest=if($PackageOnly){$null}else{$latestPath}}
