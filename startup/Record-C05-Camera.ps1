param([int] $Port, [string] $Directory)
$ErrorActionPreference = 'Stop'
$client = New-Object Net.WebClient
$client.Proxy = $null
$digest = [Security.Cryptography.SHA256]::Create()
$previous = ''
$sequence = 0
$retryMs = 450
$nextStatus = [DateTime]::MinValue
$statusFile = Join-Path $Directory 'dashboard.jsonl'
try {
    while ($true) {
        if ([DateTime]::UtcNow -ge $nextStatus) {
            try {
                $snapshot = $client.DownloadString("http://127.0.0.1:$Port/status.json") | ConvertFrom-Json
                $entry = @{utc=[DateTime]::UtcNow.ToString('o'); data=$snapshot}
                $line = $entry | ConvertTo-Json -Depth 24 -Compress
                [IO.File]::AppendAllText($statusFile, $line + [Environment]::NewLine)
            } catch [Net.WebException] {
                # A gap is shown as missing telemetry during replay.
            }
            $nextStatus = [DateTime]::UtcNow.AddSeconds(1)
        }
        try {
            $bytes = $client.DownloadData("http://127.0.0.1:$Port/camera.jpg")
            $retryMs = 450
        } catch [Net.WebException] {
            Start-Sleep -Milliseconds $retryMs
            $retryMs = [Math]::Min(3000, 2 * $retryMs)
            continue
        }
        if ($bytes.Length -ge 4 -and $bytes[0] -eq 255 -and $bytes[1] -eq 216 -and
            $bytes[-2] -eq 255 -and $bytes[-1] -eq 217) {
            $hash = [Convert]::ToBase64String($digest.ComputeHash($bytes))
            if ($hash -ne $previous) {
                $sequence++
                $name = '{0:D6}_{1}.jpg' -f $sequence,[DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
                $file = Join-Path $Directory $name
                [IO.File]::WriteAllBytes("$file.part", $bytes)
                [IO.File]::Move("$file.part", $file)
                $previous = $hash
            }
        }
        Start-Sleep -Milliseconds 200
    }
} finally {
    $digest.Dispose()
    $client.Dispose()
}
