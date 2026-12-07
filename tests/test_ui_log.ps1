$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'app\ui\log-reader.ps1')
$path = Join-Path $root ('data\ui-log-test-' + [Guid]::NewGuid().ToString('N') + '.log')
try {
    [IO.File]::WriteAllText($path, '{"message":"Waiting","waiting":true}')
    $batch = Read-UiLogBatch $path 0
    if ($batch.Lines.Count -ne 0 -or $batch.NextOffset -ne 0) { throw 'Partial log was consumed.' }
    [IO.File]::AppendAllText($path, "`n")
    $batch = Read-UiLogBatch $path 0
    if ($batch.Lines.Count -ne 1 -or -not ($batch.Lines[0] | ConvertFrom-Json).waiting) { throw 'Waiting event was lost.' }
    [IO.File]::AppendAllText($path, '{"message":"Next')
    $batch = Read-UiLogBatch $path 1
    if ($batch.Lines.Count -ne 0 -or $batch.NextOffset -ne 1) { throw 'Unfinished next event was consumed.' }
    [IO.File]::AppendAllText($path, '"}' + "`n")
    $batch = Read-UiLogBatch $path 1
    if ($batch.Lines.Count -ne 1 -or ($batch.Lines[0] | ConvertFrom-Json).message -ne 'Next') { throw 'Finished event not received.' }
    $batch = Read-UiLogBatch $path 2
    if ($batch.Lines.Count -ne 0) { throw 'Log events were duplicated.' }
    Write-Output 'UI log reader: partial events retained, completed events delivered once.'
} finally {
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
}
