param([string]$Pattern = 'test_*.py')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
& (Join-Path $PSScriptRoot 'configure-runtime.ps1')
Push-Location -LiteralPath $root
try {
    & (Join-Path $root '.runtime\python.exe') -m unittest discover -s tests -p $Pattern -v
    $testExitCode = $LASTEXITCODE
} finally { Pop-Location }
exit $testExitCode
