param([Parameter(Mandatory=$true,ParameterSetName='GitHub')][string]$Repository,
      [Parameter(Mandatory=$true,ParameterSetName='Https')][string]$ManifestUrl)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'update-source.ps1')
$root=Split-Path -Parent $PSScriptRoot
$config=if($PSCmdlet.ParameterSetName -eq 'GitHub'){@{provider='github';repository=$Repository}}else{@{provider='https';manifest_url=$ManifestUrl}}
if(-not (Test-UpdateConfiguration ([pscustomobject]$config))){throw 'An update source is required.'}
[IO.File]::WriteAllText((Join-Path $root 'config\updates.json'),($config|ConvertTo-Json),(New-Object Text.UTF8Encoding($true)))
Write-Output 'Update source configured. Reopen the app to check for releases.'
