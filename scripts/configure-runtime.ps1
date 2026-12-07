$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$pth = Join-Path $root '.runtime\python313._pth'
if (-not (Test-Path -LiteralPath $pth)) {
    throw 'Python runtime not found. Open Edge Rewards.exe to install it.'
}
$paths = "python313.zip`r`n.`r`n..`r`n..\app`r`n..\scripts\diagnostics`r`nLib\site-packages`r`nimport site`r`n"
if ([IO.File]::ReadAllText($pth) -ne $paths) {
    [IO.File]::WriteAllText($pth, $paths)
}
