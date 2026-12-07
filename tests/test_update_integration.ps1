$ErrorActionPreference='Stop'
$workspace=Split-Path -Parent $PSScriptRoot
. (Join-Path $workspace 'scripts\update-core.ps1')
$fixture=Join-Path $workspace ('data\update-integration-test-'+[Guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $fixture -Force
$utf8=New-Object Text.UTF8Encoding($false)
$children=New-Object 'Collections.Generic.List[Diagnostics.Process]'
function Assert-Integration($condition,[string]$message){if(-not $condition){throw $message}}
function Write-IntegrationFile([string]$base,[string]$relative,[string]$value){
    $path=Join-Path $base $relative
    $null=New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force
    [IO.File]::WriteAllText($path,$value,$utf8)
}
function New-IntegrationTarget([string]$name){
    $target=Join-Path $fixture $name
    foreach($entry in @(
        @('app\app.ps1','# old app fixture'),
        @('app\version.json','{"version":"1.0.0"}'),
        @('Edge Rewards.exe','fixture launcher: never execute'),
        @('config\updates.json','{"provider":"github","repository":"personal/channel"}'),
        @('config\queries.txt','personal search settings'),
        @('data\accounts.json','private account data'),
        @('data\profiles\account\Cookies','private login session'),
        @('.runtime\python\keep.txt','installed runtime'),
        @('notes.txt','personal root file'))){Write-IntegrationFile $target $entry[0] $entry[1]}
    return $target
}
function Assert-IntegrationPreserved([string]$target){
    foreach($entry in @(
        @('config\updates.json','{"provider":"github","repository":"personal/channel"}'),
        @('config\queries.txt','personal search settings'),
        @('data\accounts.json','private account data'),
        @('data\profiles\account\Cookies','private login session'),
        @('.runtime\python\keep.txt','installed runtime'),
        @('notes.txt','personal root file'))){
        Assert-Integration ([IO.File]::ReadAllText((Join-Path $target $entry[0])) -ceq $entry[1]) ('Personal content changed: '+$entry[0])
    }
}
function New-HelperProcess([string]$target,[string]$stage,[int]$parentId,[string]$label,[switch]$Restart){
    # Run the current trusted helper from outside the payload it is replacing.
    $helper=Join-Path $fixture ('helper-'+$label)
    $null=New-Item -ItemType Directory -Path $helper -Force
    foreach($name in @('apply-update.ps1','update-core.ps1')){
        Copy-Item -LiteralPath (Join-Path $workspace ('scripts\'+$name)) -Destination (Join-Path $helper $name)
    }
    $arguments='-NoProfile -ExecutionPolicy Bypass -File "{0}" -Root "{1}" -StageDirectory "{2}" -ParentProcessId {3} -NonInteractive' -f (Join-Path $helper 'apply-update.ps1'),$target,$stage,$parentId
    if(-not $Restart){$arguments+=' -NoRestart'}
    $powershell=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $child=Start-Process -FilePath $powershell -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $fixture ($label+'.out.log')) -RedirectStandardError (Join-Path $fixture ($label+'.error.log'))
    # Force handle acquisition before a short lived process can exit.
    $null=$child.Handle
    $children.Add($child)
    return $child
}
function New-StubStage([string]$name){
    $directory=Join-Path $fixture $name
    $null=Expand-ValidatedUpdate $package.Archive $package.Sha256 $directory
    # Replace the real launcher and update its trusted fixture manifest before any restart test.
    Copy-Item -LiteralPath $restartStub -Destination (Join-Path $directory 'Edge Rewards.exe') -Force
    $manifestPath=Join-Path $directory 'release.json'
    $release=[IO.File]::ReadAllText($manifestPath)|ConvertFrom-Json
    $record=@($release.files|Where-Object{$_.path -ceq 'Edge Rewards.exe'})
    Assert-Integration ($record.Count -eq 1) 'Fixture manifest does not contain exactly one launcher.'
    $record[0].sha256=(Get-FileHash -LiteralPath $restartStub -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText($manifestPath,($release|ConvertTo-Json -Depth 6),$utf8)
    return $directory
}
function Assert-RestartMarker([string]$target,[string]$expectedVersion){
    $marker=Join-Path $target 'data\restart-marker.json'
    $timer=[Diagnostics.Stopwatch]::StartNew()
    while(-not [IO.File]::Exists($marker) -and $timer.ElapsedMilliseconds -lt 5000){Start-Sleep -Milliseconds 50}
    Assert-Integration ([IO.File]::Exists($marker)) 'Fixture launcher did not restart.'
    $restartedVersion=[IO.File]::ReadAllText($marker)|ConvertFrom-Json
    Assert-Integration ($restartedVersion.version -eq $expectedVersion) 'Fixture launcher started before installation or recovery completed.'
}
try{
    $package=& (Join-Path $workspace 'scripts\build-release.ps1') -Version '1.0.1' -PackageOnly -SourceRoot $workspace -OutputDirectory (Join-Path $fixture 'release')
    $stage=Join-Path $fixture 'direct-stage'
    $expanded=Expand-ValidatedUpdate $package.Archive $package.Sha256 $stage
    Assert-Integration ($expanded.Version -eq '1.0.1') 'Real generated package did not validate.'
    $direct=New-IntegrationTarget 'direct-target'
    $installed=Install-StagedUpdate $direct $stage
    Assert-Integration ($installed.Version -eq '1.0.1' -and $installed.PreservedConfigFiles -eq 2) 'Real generated package did not install or preserve configuration.'
    Assert-IntegrationPreserved $direct
    $manifest=[IO.File]::ReadAllText((Join-Path $stage 'release.json'))|ConvertFrom-Json
    foreach($record in @($manifest.files|Where-Object{-not $_.path.StartsWith('config/')})){
        $hash=(Get-FileHash -LiteralPath (Join-Path $direct $record.path) -Algorithm SHA256).Hash
        Assert-Integration ($hash -ieq $record.sha256) ('Installed file differs from release: '+$record.path)
    }

    $helperTarget=New-IntegrationTarget 'helper-target'
    $metadataPath=Join-Path $fixture 'available.json'
    $metadata=@{status='available';update=@{version='1.0.1';download_url='https://github.com/personal/channel/releases/download/v1.0.1/EdgeRewards-update.zip';sha256=$package.Sha256;notes='Integration fixture'}}
    [IO.File]::WriteAllText($metadataPath,($metadata|ConvertTo-Json -Depth 5),$utf8)
    $downloadFixture=[pscustomobject]@{Archive=$package.Archive;Calls=0}
    function Invoke-WebRequest {
        param([switch]$UseBasicParsing,[string]$Uri,[string]$OutFile,[int]$TimeoutSec,$Headers)
        Assert-Integration ($Uri -eq 'https://github.com/personal/channel/releases/download/v1.0.1/EdgeRewards-update.zip') 'Worker requested an unexpected package URL.'
        $downloadFixture.Calls++
        Copy-Item -LiteralPath $downloadFixture.Archive -Destination $OutFile
    }
    $downloadResult=Join-Path $fixture 'download-result.json'
    & (Join-Path $workspace 'scripts\check-update.ps1') -Root $helperTarget -ResultPath $downloadResult -Download -MetadataPath $metadataPath
    $ready=[IO.File]::ReadAllText($downloadResult)|ConvertFrom-Json
    if($ready.status -ne 'ready'){
        $downloadLog=Join-Path $helperTarget 'data\update-check.log'
        if(Test-Path -LiteralPath $downloadLog){throw ('Offline download worker failed: '+[IO.File]::ReadAllText($downloadLog))}
    }
    Assert-Integration ($ready.status -eq 'ready' -and $downloadFixture.Calls -eq 1) ('Offline download worker did not validate package: '+[IO.File]::ReadAllText($downloadResult))
    $helperStage=$ready.stage_directory
    Assert-Integration ($helperStage.StartsWith((Join-Path $helperTarget '.updates\'),[StringComparison]::OrdinalIgnoreCase)) 'Worker staged package outside the app update folder.'
    $parentScript=Join-Path $fixture 'parent.ps1'
    [IO.File]::WriteAllText($parentScript,'Start-Sleep -Seconds 4',$utf8)
    $powershell=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $parent=Start-Process -FilePath $powershell -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "'+$parentScript+'"') -WindowStyle Hidden -PassThru
    $null=$parent.Handle;$children.Add($parent)
    $helper=New-HelperProcess $helperTarget $helperStage $parent.Id 'install'
    Assert-Integration (-not $helper.WaitForExit(300)) 'Helper did not wait for the parent app.'
    Assert-Integration ((Get-AppVersion $helperTarget) -eq [Version]'1.0.0') 'Helper modified app files before the parent closed.'
    Assert-Integration ($helper.WaitForExit(20000)) 'Helper did not finish installation after the parent closed.'
    Assert-Integration ($helper.ExitCode -eq 0) ('Helper failed: '+[IO.File]::ReadAllText((Join-Path $fixture 'install.out.log'))+[IO.File]::ReadAllText((Join-Path $fixture 'install.error.log')))
    Assert-Integration ((Get-AppVersion $helperTarget) -eq [Version]'1.0.1') 'Helper did not install the new version.'
    Assert-IntegrationPreserved $helperTarget
    Assert-Integration ([IO.File]::ReadAllText((Join-Path $helperTarget 'data\update-install.log')).Contains('Updated to 1.0.1')) 'Helper did not record the installed version.'

    $checksumTarget=New-IntegrationTarget 'checksum-target'
    $metadata.update.sha256='0'*64
    [IO.File]::WriteAllText($metadataPath,($metadata|ConvertTo-Json -Depth 5),$utf8)
    $checksumResult=Join-Path $fixture 'checksum-result.json'
    & (Join-Path $workspace 'scripts\check-update.ps1') -Root $checksumTarget -ResultPath $checksumResult -Download -MetadataPath $metadataPath
    $rejected=[IO.File]::ReadAllText($checksumResult)|ConvertFrom-Json
    Assert-Integration ($rejected.status -eq 'error' -and $rejected.phase -eq 'download') 'Download worker accepted an incorrect archive hash.'
    Assert-Integration ((Get-AppVersion $checksumTarget) -eq [Version]'1.0.0') 'Failed download changed app version.'
    Assert-IntegrationPreserved $checksumTarget

    # The helper must reject a package edited after download without closing or launching any real app.
    $badTarget=New-IntegrationTarget 'tamper-target'
    $badStage=Join-Path $fixture 'tamper-stage'
    $null=Expand-ValidatedUpdate $package.Archive $package.Sha256 $badStage
    Write-IntegrationFile $badStage 'app\app.ps1' '# tampered payload'
    $badHelper=New-HelperProcess $badTarget $badStage 2147483647 'tamper'
    Assert-Integration ($badHelper.WaitForExit(15000)) 'Rejecting helper did not finish.'
    Assert-Integration ($badHelper.ExitCode -eq 1) 'Helper accepted a tampered stage.'
    Assert-Integration ((Get-AppVersion $badTarget) -eq [Version]'1.0.0') 'Rejected package changed the installed version.'
    Assert-Integration ([IO.File]::ReadAllText((Join-Path $badTarget 'app\app.ps1')) -eq '# old app fixture') 'Rejected package changed the old app.'
    Assert-IntegrationPreserved $badTarget

    # Exercise actual Start-Process restart behavior using a harmless compiled launcher stub.
    # It only copies this fixture's version JSON into a marker, without UI, Edge or network calls.
    $stubDirectory=Join-Path $fixture 'restart-stub'
    $null=New-Item -ItemType Directory -Path $stubDirectory -Force
    $restartStub=Join-Path $stubDirectory 'Edge Rewards.exe'
    Add-Type -OutputAssembly $restartStub -OutputType WindowsApplication -TypeDefinition @'
using System;
using System.IO;
using System.Reflection;
public static class UpdateRestartFixture {
    [STAThread]
    public static void Main() {
        string root = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
        string data = Path.Combine(root, "data");
        string temporary = Path.Combine(data, "restart-marker.json.tmp");
        Directory.CreateDirectory(data);
        File.WriteAllText(temporary, File.ReadAllText(Path.Combine(root, "app", "version.json")));
        File.Move(temporary, Path.Combine(data, "restart-marker.json"));
    }
}
'@
    $restartTarget=New-IntegrationTarget 'restart-target'
    Copy-Item -LiteralPath $restartStub -Destination (Join-Path $restartTarget 'Edge Rewards.exe') -Force
    $restartStage=New-StubStage 'restart-stage'
    Assert-Integration (-not [IO.File]::Exists((Join-Path $restartTarget 'data\restart-marker.json'))) 'Restart fixture ran before installation.'
    $restartHelper=New-HelperProcess $restartTarget $restartStage 2147483647 'restart-success' -Restart
    Assert-Integration ($restartHelper.WaitForExit(15000) -and $restartHelper.ExitCode -eq 0) 'Helper did not install and restart the fixture launcher.'
    Assert-RestartMarker $restartTarget '1.0.1'
    Assert-IntegrationPreserved $restartTarget

    $rejectedTarget=New-IntegrationTarget 'restart-rejected-target'
    Copy-Item -LiteralPath $restartStub -Destination (Join-Path $rejectedTarget 'Edge Rewards.exe') -Force
    $rejectedStage=New-StubStage 'restart-rejected-stage'
    Write-IntegrationFile $rejectedStage 'app\app.ps1' '# rejected fixture'
    $rejectedHelper=New-HelperProcess $rejectedTarget $rejectedStage 2147483647 'restart-rejected' -Restart
    Assert-Integration ($rejectedHelper.WaitForExit(15000) -and $rejectedHelper.ExitCode -eq 1) 'Tampered restart fixture was not rejected.'
    Assert-RestartMarker $rejectedTarget '1.0.0'
    Assert-Integration ([IO.File]::ReadAllText((Join-Path $rejectedTarget 'app\app.ps1')) -eq '# old app fixture') 'Rejected restart fixture changed the app.'
    Assert-IntegrationPreserved $rejectedTarget

    $rollbackTarget=New-IntegrationTarget 'restart-rollback-target'
    Copy-Item -LiteralPath $restartStub -Destination (Join-Path $rollbackTarget 'Edge Rewards.exe') -Force
    $rollbackStage=New-StubStage 'restart-rollback-stage'
    $rollbackManifest=[IO.File]::ReadAllText((Join-Path $rollbackStage 'release.json'))|ConvertFrom-Json
    $lockedRecord=@($rollbackManifest.files|Where-Object{$_.path.StartsWith('assets/')}|Select-Object -First 1)
    Assert-Integration ($lockedRecord.Count -eq 1) 'Real package has no asset for rollback failure injection.'
    $lockedRelative=$lockedRecord[0].path
    Write-IntegrationFile $rollbackTarget $lockedRelative 'old locked asset'
    $lockedFile=[IO.File]::Open((Join-Path $rollbackTarget $lockedRelative),[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try{
        $rollbackHelper=New-HelperProcess $rollbackTarget $rollbackStage 2147483647 'restart-rollback' -Restart
        Assert-Integration ($rollbackHelper.WaitForExit(15000) -and $rollbackHelper.ExitCode -eq 1) 'Locked-file update unexpectedly succeeded.'
        Assert-RestartMarker $rollbackTarget '1.0.0'
    }finally{$lockedFile.Dispose()}
    Assert-Integration ([IO.File]::ReadAllText((Join-Path $rollbackTarget 'app\app.ps1')) -eq '# old app fixture') 'Rollback restart did not restore the old app.'
    Assert-Integration ([IO.File]::ReadAllText((Join-Path $rollbackTarget $lockedRelative)) -eq 'old locked asset') 'Rollback changed the locked original asset.'
    Assert-Integration ([IO.File]::ReadAllText((Join-Path $rollbackTarget 'data\update-install.log')).Contains('previous app files restored')) 'Locked-file test did not exercise completed rollback.'
    Assert-IntegrationPreserved $rollbackTarget
    Write-Output 'Update integration: real release ZIP, offline download worker, exact installed hashes, personal-data preservation, helper wait/apply, checksum/tamper rejection, stub restart after success and previous-version restart after rejection/rollback passed. No network request or real app launcher was executed.'
}finally{
    foreach($child in $children){try{if(-not $child.HasExited){$child.Kill();$null=$child.WaitForExit(5000)}}finally{$child.Dispose()}}
    $resolved=[IO.Path]::GetFullPath($fixture)
    $prefix=[IO.Path]::GetFullPath((Join-Path $workspace 'data'))+'\update-integration-test-'
    if(-not $resolved.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid integration-test cleanup path.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
