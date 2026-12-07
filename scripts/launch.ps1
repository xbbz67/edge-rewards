$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$root = Split-Path -Parent $PSScriptRoot
$data = Join-Path $root 'data'
$mutex = $null
try {
    New-Item -ItemType Directory -Path $data -Force | Out-Null
    $hash = [Security.Cryptography.SHA256]::Create()
    try { $key = [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant()))).Replace('-', '') }
    finally { $hash.Dispose() }
    $created = $false
    $mutex = New-Object Threading.Mutex($true, "Local\EdgeRewardsLauncher_$key", [ref]$created)
    if (-not $created) { return }
    if (-not (Test-Path -LiteralPath (Join-Path $root '.runtime\Lib\site-packages\playwright\__init__.py'))) {
        & (Join-Path $PSScriptRoot 'setup.ps1')
    }
    & (Join-Path $PSScriptRoot 'configure-runtime.ps1')
    & (Join-Path $root 'app\app.ps1')
} catch {
    $_ | Out-String | Set-Content -LiteralPath (Join-Path $data 'launcher-error.log') -Encoding UTF8
    [Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Edge Rewards', 'OK', 'Error') | Out-Null
} finally {
    if ($mutex) {
        if ($created) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}
