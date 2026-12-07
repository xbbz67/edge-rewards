function Read-UiLogBatch([string]$Path, [int]$Offset) {
    try { $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) }
    catch [IO.IOException] { return $null }
    $parts = $raw.Split([char]10)
    $count = $parts.Length - 1
    if ($Offset -gt $count) { $Offset = 0 }
    $lines = @()
    if ($count -gt $Offset) { $lines = @($parts[$Offset..($count-1)]) }
    return [pscustomobject]@{Lines=$lines; NextOffset=$count}
}
