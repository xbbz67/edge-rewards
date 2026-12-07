$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'app\ui\worker-process.ps1')
$folder=Join-Path $root ('data\worker-process-test-' + [Guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $folder
try {
    $fixture=Join-Path $folder 'child.py'
    [IO.File]::WriteAllText($fixture,"import sys`nprint('finished', flush=True)`nraise SystemExit(int(sys.argv[1]))`n")
    foreach($expected in @(0,0,0,3,0)) {
        $child=Start-UiWorkerProcess (Join-Path $root '.runtime\python.exe') ('"{0}" {1}' -f $fixture,$expected) $root (Join-Path $folder 'stdout.log') (Join-Path $folder 'stderr.log')
        try {
            if(-not $child.WaitForExit(10000)){throw 'Fixture did not finish.'}
            $code=Get-UiWorkerExitCode $child
            if($code -ne $expected){throw ('Incorrect exit status: expected {0}, got {1}' -f $expected,$code)}
            if(-not ([IO.File]::ReadAllText((Join-Path $folder 'stdout.log')).Contains('finished'))){throw 'Output was not flushed.'}
        } finally {$child.Dispose()}
    }
    Write-Output 'Worker process: fast success, normal stop (0), real failure (3), and output flush passed.'
} finally {
    $resolved=[IO.Path]::GetFullPath($folder)
    $parent=[IO.Path]::GetFullPath((Join-Path $root 'data'))+'\'
    if(-not $resolved.StartsWith($parent,[StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Leaf $resolved) -notlike 'worker-process-test-*'){throw 'Invalid cleanup target.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
