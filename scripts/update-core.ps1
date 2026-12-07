# Update payload handling. This module never downloads files or starts processes.
function ConvertTo-AppVersion([string]$Value) {
    if ($Value -cnotmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$') { throw 'Invalid app version; expected major.minor.patch.' }
    try { return [version]$Value } catch { throw 'Invalid app version.' }
}

function Get-AppVersion([string]$Root) {
    $path=Join-Path ([IO.Path]::GetFullPath($Root)) 'app\version.json'
    if (-not [IO.File]::Exists($path)) { return [version]'0.0.0' }
    $document=[IO.File]::ReadAllText($path,[Text.Encoding]::UTF8)|ConvertFrom-Json -ErrorAction Stop
    return ConvertTo-AppVersion ([string]$document.version)
}

function Assert-UpdatePath([string]$Path,[switch]$Directory) {
    if (-not $Path -or $Path.Contains('\') -or $Path.StartsWith('/') -or $Path.Contains(':') -or $Path -match '[\x00-\x1f<>"|?*]') { throw 'Invalid update path.' }
    $normalized=if($Directory){$Path.TrimEnd('/')}else{$Path}
    foreach($part in $normalized.Split('/')) {
        if (-not $part -or $part -in @('.','..') -or $part.TrimEnd(' ','.') -cne $part -or $part -match '^(con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)') { throw 'Unsafe update path segment.' }
    }
    if ($normalized -ceq 'release.json' -and -not $Directory) { return $normalized }
    $first=$normalized.Split('/')[0]
    if ($first -cnotin @('app','assets','scripts','config') -and $normalized -cnotin @('Edge Rewards.exe','HUONG DAN.txt')) { throw 'Update contains a protected or unsupported path.' }
    if ($first -cin @('app','assets','scripts','config') -and -not $normalized.Contains('/') -and -not $Directory) { throw 'Payload root must be a directory.' }
    return $normalized
}

function Assert-NoUpdateReparse([string]$Root,[string]$Target) {
    $rootPath=[IO.Path]::GetFullPath($Root).TrimEnd('\')
    $targetPath=[IO.Path]::GetFullPath($Target)
    if ($targetPath -ine $rootPath -and -not $targetPath.StartsWith($rootPath+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Update target escapes its root.' }
    $current=$rootPath
    if(Test-Path -LiteralPath $current){
        if((Get-Item -LiteralPath $current -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Update root must not be a link.'}
    }
    $relative=$targetPath.Substring($rootPath.Length).TrimStart('\')
    foreach($part in $relative.Split('\')) {
        if(-not $part){continue}
        $current=Join-Path $current $part
        if(Test-Path -LiteralPath $current){
            if((Get-Item -LiteralPath $current -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Update path traverses a link.'}
        }
    }
}

function Get-SafeUpdateTarget([string]$Root,[string]$Relative) {
    $null=Assert-UpdatePath $Relative
    $target=[IO.Path]::GetFullPath((Join-Path $Root ($Relative.Replace('/','\'))))
    Assert-NoUpdateReparse $Root $target
    return $target
}

function Get-ValidatedReleaseManifest([string]$Directory) {
    $rootPath=[IO.Path]::GetFullPath($Directory)
    Assert-NoUpdateReparse $rootPath (Join-Path $rootPath 'release.json')
    $manifestPath=Join-Path $rootPath 'release.json'
    if(-not [IO.File]::Exists($manifestPath) -or (Get-Item -LiteralPath $manifestPath).Length -gt 1048576){throw 'Missing or oversized release manifest.'}
    $manifest=[IO.File]::ReadAllText($manifestPath,[Text.Encoding]::UTF8)|ConvertFrom-Json -ErrorAction Stop
    $version=ConvertTo-AppVersion ([string]$manifest.version)
    $records=@($manifest.files)
    if($records.Count -lt 2 -or $records.Count -gt 5000){throw 'Invalid release file count.'}
    $seen=New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
    $casePaths=New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
    $payloadBytes=[long]0
    foreach($record in $records){
        $relative=Assert-UpdatePath ([string]$record.path)
        if($relative -ceq 'release.json' -or $record.sha256 -notmatch '^[a-fA-F0-9]{64}$' -or $seen.ContainsKey($relative)){throw 'Invalid or duplicate manifest record.'}
        $seen.Add($relative,$relative)
        $prefix=''
        foreach($part in $relative.Split('/')){
            $prefix=if($prefix){$prefix+'/'+$part}else{$part}
            if($casePaths.ContainsKey($prefix) -and $casePaths[$prefix] -cne $prefix){throw 'Case-conflicting update paths.'}
            if(-not $casePaths.ContainsKey($prefix)){$casePaths.Add($prefix,$prefix)}
        }
        $target=Get-SafeUpdateTarget $rootPath $relative
        if(-not [IO.File]::Exists($target)){throw ('Missing payload file: '+$relative)}
        $fileLength=(Get-Item -LiteralPath $target).Length
        $payloadBytes+=$fileLength
        if($fileLength -gt 67108864 -or $payloadBytes -gt 268435456){throw 'Payload exceeds size limit.'}
        if((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ine $record.sha256){throw ('Payload checksum mismatch: '+$relative)}
    }
    if(-not $seen.ContainsKey('app/version.json') -or -not $seen.ContainsKey('Edge Rewards.exe')){throw 'Release is missing its version or launcher.'}
    if((Get-AppVersion $rootPath) -ne $version){throw 'Release and app versions do not match.'}
    foreach($entry in @(Get-ChildItem -LiteralPath $rootPath -Recurse -Force)){
        if($entry.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Payload contains a link.'}
        if(-not $entry.PSIsContainer){
            $relative=$entry.FullName.Substring($rootPath.TrimEnd('\').Length+1).Replace('\','/')
            if($relative -cne 'release.json' -and -not $seen.ContainsKey($relative)){throw 'Payload contains an undeclared file.'}
        }
    }
    return [pscustomobject]@{Version=$version;Files=$records;Paths=$seen}
}

function Expand-ValidatedUpdate([string]$Archive,[string]$ExpectedSha256,[string]$StageDirectory) {
    if($ExpectedSha256 -notmatch '^[a-fA-F0-9]{64}$'){throw 'Missing valid archive SHA256.'}
    $archivePath=(Resolve-Path -LiteralPath $Archive -ErrorAction Stop).Path
    if((Get-Item -LiteralPath $archivePath).Length -gt 209715200){throw 'Update archive exceeds size limit.'}
    if((Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash -ine $ExpectedSha256){throw 'Update archive checksum mismatch.'}
    $stage=[IO.Path]::GetFullPath($StageDirectory)
    Assert-NoUpdateReparse $stage $stage
    if(Test-Path -LiteralPath $stage){if(@(Get-ChildItem -LiteralPath $stage -Force).Count){throw 'Stage directory must be empty.'}}
    else{$null=New-Item -ItemType Directory -Path $stage -Force}
    Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem
    $zip=[IO.Compression.ZipFile]::OpenRead($archivePath)
    try{
        if($zip.Entries.Count -gt 6000){throw 'Update archive contains too many entries.'}
        $seen=New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        $casePaths=New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
        $total=[long]0
        foreach($entry in $zip.Entries){
            $isDirectory=$entry.FullName.EndsWith('/')
            $relative=Assert-UpdatePath $entry.FullName -Directory:$isDirectory
            if(-not $seen.Add($relative)){throw 'Duplicate archive entry.'}
            $prefix=''
            foreach($part in $relative.Split('/')){
                $prefix=if($prefix){$prefix+'/'+$part}else{$part}
                if($casePaths.ContainsKey($prefix) -and $casePaths[$prefix] -cne $prefix){throw 'Case-conflicting archive entries.'}
                if(-not $casePaths.ContainsKey($prefix)){$casePaths.Add($prefix,$prefix)}
            }
            $kind=($entry.ExternalAttributes -shr 16) -band 0xF000
            if(($entry.ExternalAttributes -band 0x400) -or $kind -notin @(0,0x4000,0x8000)){throw 'Archive link or special file is unsupported.'}
            $total+=$entry.Length
            if($entry.Length -gt 67108864 -or $total -gt 268435456){throw 'Uncompressed update exceeds size limit.'}
        }
        if(-not $seen.Contains('release.json')){throw 'Archive has no release manifest.'}
        foreach($entry in $zip.Entries){
            $relative=Assert-UpdatePath $entry.FullName -Directory:($entry.FullName.EndsWith('/'))
            if($entry.FullName.EndsWith('/')){
                $target=[IO.Path]::GetFullPath((Join-Path $stage $relative.Replace('/','\')))
                Assert-NoUpdateReparse $stage $target
                $null=New-Item -ItemType Directory -Path $target -Force
                continue
            }
            $target=Get-SafeUpdateTarget $stage $relative
            $null=New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force
            $entryStream=$entry.Open();$outputStream=[IO.File]::Create($target)
            try{
                $buffer=New-Object byte[] 81920;$written=[long]0
                while(($read=$entryStream.Read($buffer,0,$buffer.Length)) -gt 0){
                    $written+=$read
                    if($written -gt $entry.Length -or $written -gt 67108864){throw 'Archive entry exceeds its declared size.'}
                    $outputStream.Write($buffer,0,$read)
                }
                if($written -ne $entry.Length){throw 'Archive entry length mismatch.'}
            }finally{$outputStream.Dispose();$entryStream.Dispose()}
        }
    }finally{$zip.Dispose()}
    $manifest=Get-ValidatedReleaseManifest $stage
    return [pscustomobject]@{StageDirectory=$stage;Version=$manifest.Version.ToString();FileCount=$manifest.Files.Count}
}

function Install-StagedUpdate([string]$Root,[string]$StageDirectory) {
    $rootPath=[IO.Path]::GetFullPath($Root).TrimEnd('\')
    if($rootPath -eq [IO.Path]::GetPathRoot($rootPath).TrimEnd('\') -or -not [IO.File]::Exists((Join-Path $rootPath 'app\app.ps1')) -or -not [IO.File]::Exists((Join-Path $rootPath 'Edge Rewards.exe'))){throw 'Target is not an installed app folder.'}
    Assert-NoUpdateReparse $rootPath $rootPath
    $manifest=Get-ValidatedReleaseManifest $StageDirectory
    if($manifest.Version -le (Get-AppVersion $rootPath)){throw 'Update version must be newer than the installed version.'}
    $backup=Join-Path $rootPath ('.updates\rollback-'+[Guid]::NewGuid().ToString('N'))
    Assert-NoUpdateReparse $rootPath $backup
    $null=New-Item -ItemType Directory -Path $backup -Force
    $journal=New-Object 'Collections.Generic.List[object]'
    $installed=0;$preserved=0
    # Commit version last so its value does not claim a partial update succeeded.
    $ordered=@($manifest.Files | Where-Object {$_.path -cne 'app/version.json'})+@($manifest.Files | Where-Object {$_.path -ceq 'app/version.json'})
    try{
        foreach($record in $ordered){
            $relative=[string]$record.path
            $target=Get-SafeUpdateTarget $rootPath $relative
            $source=Get-SafeUpdateTarget $StageDirectory $relative
            if($relative.StartsWith('config/',[StringComparison]::Ordinal) -and (Test-Path -LiteralPath $target)){$preserved++;continue}
            if(Test-Path -LiteralPath $target -PathType Container){throw 'A target file is a directory.'}
            $existed=[IO.File]::Exists($target)
            $saved=Join-Path $backup $relative.Replace('/','\')
            $null=New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force
            if($existed){
                $null=New-Item -ItemType Directory -Path (Split-Path -Parent $saved) -Force
                [IO.File]::Copy($target,$saved,$false)
            }
            $temporary=$target+'.update-'+[Guid]::NewGuid().ToString('N')
            try{
                [IO.File]::Copy($source,$temporary,$false)
                if((Get-FileHash -LiteralPath $temporary -Algorithm SHA256).Hash -ine $record.sha256){throw 'Staged file changed during installation.'}
                if($existed){[IO.File]::Replace($temporary,$target,[NullString]::Value)}else{[IO.File]::Move($temporary,$target)}
                $journal.Add([pscustomobject]@{Target=$target;Backup=$saved;Existed=$existed})
                $installed++
            }finally{if([IO.File]::Exists($temporary)){[IO.File]::Delete($temporary)}}
        }
    }catch{
        $failure=$_;$rollbackFailures=New-Object 'Collections.Generic.List[string]'
        for($i=$journal.Count-1;$i -ge 0;$i--){
            $item=$journal[$i]
            try{
                Assert-NoUpdateReparse $rootPath $item.Target
                if($item.Existed){
                    $restore=$item.Target+'.restore-'+[Guid]::NewGuid().ToString('N')
                    try{[IO.File]::Copy($item.Backup,$restore,$false);[IO.File]::Replace($restore,$item.Target,[NullString]::Value)}
                    finally{if([IO.File]::Exists($restore)){[IO.File]::Delete($restore)}}
                }else{[IO.File]::Delete($item.Target)}
            }catch{$rollbackFailures.Add($item.Target)}
        }
        if($rollbackFailures.Count){throw ('Update failed and rollback needs recovery from '+$backup+'. '+$failure.Exception.Message)}
        throw ('Update failed; previous app files restored. '+$failure.Exception.Message)
    }
    return [pscustomobject]@{Version=$manifest.Version.ToString();InstalledFiles=$installed;PreservedConfigFiles=$preserved;BackupDirectory=$backup}
}
