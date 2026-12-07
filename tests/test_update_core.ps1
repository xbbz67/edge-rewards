$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem
$workspaceRoot=Split-Path -Parent $PSScriptRoot
. (Join-Path $workspaceRoot 'scripts\update-core.ps1')
$fixture=Join-Path $workspaceRoot ('data\update-core-test-'+[Guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $fixture
function Assert-Update($condition,[string]$message){if(-not $condition){throw $message}}
function Assert-Rejected([scriptblock]$action,[string]$message){$rejected=$false;try{& $action|Out-Null}catch{$rejected=$true};Assert-Update $rejected $message}
function Write-FixtureFile([string]$base,[string]$relative,[string]$text){
    $path=Join-Path $base $relative.Replace('/','\')
    $null=New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force
    [IO.File]::WriteAllText($path,$text,(New-Object Text.UTF8Encoding($false)))
}
function New-Payload([string]$name,[switch]$Rollback){
    $directory=Join-Path $fixture $name
    $files=[ordered]@{'app/app.ps1'='new-app';'app/version.json'='{"version":"1.0.1"}';'Edge Rewards.exe'='new-launcher';'assets/demo.txt'='new-asset';'config/queries.txt'='new-default';'config/new-default.json'='{}'}
    if($Rollback){$files['assets/new.bin']='new-file';$files['assets/locked.bin']='new-locked'}
    $records=@()
    foreach($key in $files.Keys){
        Write-FixtureFile $directory $key $files[$key]
        $hash=(Get-FileHash -LiteralPath (Join-Path $directory $key.Replace('/','\')) -Algorithm SHA256).Hash.ToLowerInvariant()
        $records+=@{path=$key;sha256=$hash}
    }
    Write-FixtureFile $directory 'release.json' (@{version='1.0.1';files=$records}|ConvertTo-Json -Depth 5)
    return $directory
}
function New-Archive([string]$payload,[string]$name,[object[]]$Extra=@()){
    $archive=Join-Path $fixture ($name+'.zip')
    $zip=[IO.Compression.ZipFile]::Open($archive,[IO.Compression.ZipArchiveMode]::Create)
    try{
        foreach($file in @(Get-ChildItem -LiteralPath $payload -File -Recurse)){
            $relative=$file.FullName.Substring($payload.Length+1).Replace('\','/')
            $null=[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$file.FullName,$relative)
        }
        foreach($extraEntry in $Extra){
            $entry=$zip.CreateEntry($extraEntry.path)
            if($null -ne $extraEntry.attributes){$entry.ExternalAttributes=$extraEntry.attributes}
            $writer=New-Object IO.StreamWriter($entry.Open())
            try{$writer.Write('extra')}finally{$writer.Dispose()}
        }
    }finally{$zip.Dispose()}
    return $archive
}
function New-Installed([string]$name){
    $directory=Join-Path $fixture $name
    foreach($entry in @(@('app/app.ps1','old-app'),@('app/version.json','{"version":"1.0.0"}'),@('Edge Rewards.exe','old-launcher'),@('assets/demo.txt','old-asset'),@('assets/locked.bin','old-locked'),@('config/queries.txt','personal-queries'),@('data/session.txt','personal-session'),@('.runtime/keep.txt','private-runtime'),@('notes.txt','personal-notes'))){Write-FixtureFile $directory $entry[0] $entry[1]}
    return $directory
}
try{
    $payload=New-Payload 'payload'
    $archive=New-Archive $payload 'valid'
    $digest=(Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    $stage=Join-Path $fixture 'stage'
    $expanded=Expand-ValidatedUpdate $archive $digest $stage
    Assert-Update ($expanded.Version -eq '1.0.1' -and $expanded.FileCount -eq 6) 'Valid package failed validation.'
    $installed=New-Installed 'installed'
    $result=Install-StagedUpdate $installed $stage
    Assert-Update ((Get-AppVersion $installed) -eq [version]'1.0.1') 'Version was not updated.'
    Assert-Update ([IO.File]::ReadAllText((Join-Path $installed 'app/app.ps1')) -eq 'new-app') 'App was not replaced.'
    Assert-Update ([IO.File]::ReadAllText((Join-Path $installed 'config/queries.txt')) -eq 'personal-queries') 'Personal configuration was replaced.'
    Assert-Update ([IO.File]::Exists((Join-Path $installed 'config/new-default.json'))) 'Missing config default was not installed.'
    foreach($pair in @(@('data/session.txt','personal-session'),@('.runtime/keep.txt','private-runtime'),@('notes.txt','personal-notes'))){Assert-Update ([IO.File]::ReadAllText((Join-Path $installed $pair[0])) -eq $pair[1]) 'Update changed user content.'}
    Assert-Update ($result.PreservedConfigFiles -eq 1) 'Preserved config count is incorrect.'
    Assert-Rejected {Install-StagedUpdate $installed $stage} 'Same version was installed again.'
    Assert-Rejected {Expand-ValidatedUpdate $archive ('0'*64) (Join-Path $fixture 'wrong-sha')} 'Wrong archive checksum accepted.'
    foreach($badPath in @('../outside.txt','app/../../outside.txt','data/accounts.json','.runtime/python.exe','C:/outside.txt','app/a:stream','app/CON.txt','app/file.','app/file ','app\bad.py')){
        Assert-Rejected {Assert-UpdatePath $badPath} ('Unsafe path accepted: '+$badPath)
    }
    $badCases=@(
        @{name='traversal';path='../outside.txt'},
        @{name='protected';path='data/accounts.json'},
        @{name='undeclared';path='app/extra.py'},
        @{name='duplicate';path='app/app.ps1'},
        @{name='case-prefix';path='app/APP.ps1'},
        @{name='symlink';path='assets/link';attributes=-1577123840}
    )
    foreach($case in $badCases){
        $badZip=New-Archive $payload $case.name @($case)
        $badHash=(Get-FileHash -LiteralPath $badZip -Algorithm SHA256).Hash
        Assert-Rejected {Expand-ValidatedUpdate $badZip $badHash (Join-Path $fixture ('stage-'+$case.name))} ('Bad archive accepted: '+$case.name)
    }
    Write-FixtureFile $stage 'assets/demo.txt' 'tampered-after-download'
    Assert-Rejected {Install-StagedUpdate (New-Installed 'tamper-target') $stage} 'Tampered stage accepted.'

    $rollbackPayload=New-Payload 'rollback-payload' -Rollback
    $rollbackTarget=New-Installed 'rollback-target'
    $locked=[IO.File]::Open((Join-Path $rollbackTarget 'assets/locked.bin'),[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try{Assert-Rejected {Install-StagedUpdate $rollbackTarget $rollbackPayload} 'Locked target update unexpectedly succeeded.'}
    finally{$locked.Dispose()}
    Assert-Update ((Get-AppVersion $rollbackTarget) -eq [version]'1.0.0') 'Failed update changed the version.'
    Assert-Update ([IO.File]::ReadAllText((Join-Path $rollbackTarget 'app/app.ps1')) -eq 'old-app') 'Rollback did not restore old app.'
    Assert-Update ([IO.File]::ReadAllText((Join-Path $rollbackTarget 'assets/demo.txt')) -eq 'old-asset') 'Rollback did not restore old asset.'
    Assert-Update (-not [IO.File]::Exists((Join-Path $rollbackTarget 'assets/new.bin'))) 'Rollback left a newly created app file.'
    Write-Output 'Update engine: validated install, archive/file hashes, protected paths, duplicates/case, special files, config/data/runtime preservation and locked-file rollback passed.'
}finally{
    $resolved=[IO.Path]::GetFullPath($fixture)
    $allowed=[IO.Path]::GetFullPath((Join-Path $workspaceRoot 'data'))+'\update-core-test-'
    if(-not $resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid test cleanup target.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
