function Start-UiWorkerProcess([string]$python, [string]$arguments, [string]$directory, [string]$outputPath, [string]$errorPath) {
    $child = Start-Process -FilePath $python -ArgumentList $arguments -WorkingDirectory $directory -WindowStyle Hidden -PassThru -RedirectStandardOutput $outputPath -RedirectStandardError $errorPath
    # Keep the process handle alive: a fast exit otherwise loses ExitCode in Windows PowerShell.
    $null = $child.Handle
    return $child
}

function Get-UiWorkerExitCode($child) {
    if (-not $child.HasExited) { throw 'Worker is still running.' }
    $child.WaitForExit()
    $code = $child.ExitCode
    if ($null -eq $code) { throw 'Worker exited without an available exit code.' }
    return [int]$code
}
