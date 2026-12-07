$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$runtime = Join-Path $root '.runtime'
$python = Join-Path $runtime 'python.exe'
New-Item -ItemType Directory -Path $runtime -Force | Out-Null
if (-not (Test-Path -LiteralPath $python)) {
    Write-Host 'Downloading Python runtime...'
    $zip = Join-Path $runtime 'python.zip'
    Invoke-WebRequest 'https://www.python.org/ftp/python/3.13.9/python-3.13.9-embed-amd64.zip' -OutFile $zip -UseBasicParsing
    Expand-Archive -LiteralPath $zip -DestinationPath $runtime -Force
    Remove-Item -LiteralPath $zip
}
& (Join-Path $PSScriptRoot 'configure-runtime.ps1')
if (-not (Test-Path -LiteralPath (Join-Path $runtime 'Lib\site-packages\pip\__init__.py'))) {
    Write-Host 'Installing pip...'
    $bootstrap = Join-Path $runtime 'get-pip.py'
    Invoke-WebRequest 'https://bootstrap.pypa.io/get-pip.py' -OutFile $bootstrap -UseBasicParsing
    & $python $bootstrap --no-warn-script-location
    if ($LASTEXITCODE -ne 0) { throw 'pip installation failed.' }
}
& $python -m pip install --disable-pip-version-check --no-warn-script-location 'playwright==1.65.2'
if ($LASTEXITCODE -ne 0) { throw 'Playwright installation failed.' }
Write-Host 'Ready. Open Edge Rewards.exe.' -ForegroundColor Green
