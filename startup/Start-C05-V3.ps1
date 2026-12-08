[CmdletBinding(DefaultParameterSetName = 'Stationary')]
param(
    [Parameter(ParameterSetName = 'Reviewed')]
    [switch] $ReviewedRace,

    [Parameter(ParameterSetName = 'ReviewedFull')]
    [switch] $ReviewedFullRace,

    [Parameter(ParameterSetName = 'ReviewedFullPractice')]
    [switch] $ReviewedFullPractice,

    [Parameter(ParameterSetName = 'Diamond')]
    [switch] $DiamondPreview,

    [Parameter(ParameterSetName = 'Replay')]
    [switch] $Replay,

    [ValidateRange(1024, 65535)]
    [int] $LocalPort = 8778,

    [switch] $PlanOnly,
    [Parameter(ParameterSetName = 'Stationary')]
    [switch] $CheckOnly
)

$ErrorActionPreference = 'Stop'
$hostName = 'tb3aerc@192.168.51.58'
$remotePort = 8778
$mode = '--stationary-check'
if ($DiamondPreview) {
    $mode = '--diamond-preview'
}
if ($ReviewedRace) {
    $mode = '--reviewed-race'
}
if ($ReviewedFullRace) {
    $mode = '--reviewed-full-race'
}
if ($ReviewedFullPractice) {
    $mode = '--reviewed-full-practice'
}
if ($Replay) {
    $mode = '--replay'
    $remotePort = 8793
    if (-not $PSBoundParameters.ContainsKey('LocalPort')) { $LocalPort = 8794 }
}

# The Pi-side V3 entry checks the deployed versions and supplies host power telemetry.
$remote = "bash ~/c05-start-v3.sh $mode"
if ($CheckOnly) { $remote = "bash ~/c05-start-v3.sh --check --stationary-check" }
if (-not $Replay) {
    $steps = foreach ($file in 'Recover-C05-Container.py','Recover-C05-Devices.py') {
        $payload = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $file)))
        "printf %s $payload | base64 -d | python3 -B -"
    }
    $startup = ($steps -join ' && ') + " && exec $remote"
    # Keep SSH's terminal available for route review after both static checks.
    $remote = "flock -n -o ~/c05-v3-startup.lock bash -o pipefail -c '$startup'"
}
$forward = "127.0.0.1:${LocalPort}:127.0.0.1:$remotePort"
if ($PlanOnly) {
    [pscustomobject] @{
        Target = $hostName
        Mode = $mode
        Forward = $forward
        Command = $remote
    }
    return
}

Write-Host "C05 $mode | http://127.0.0.1:$LocalPort/"
Write-Host 'Open the dashboard after the remote terminal reports Browser dashboard.'
$capture = $null
try {
    if ($ReviewedRace -or $ReviewedFullRace -or $ReviewedFullPractice) {
        if ([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners().Port -contains $LocalPort) {
            throw "Preview port $LocalPort is already occupied."
        }
        $recordings = Join-Path (Split-Path $PSScriptRoot) 'C05-Recordings\YOLO'
        $session = Join-Path $recordings ("{0}-{1}" -f (Get-Date -Format 'yyyyMMdd-HHmmss-fff'), $PID)
        New-Item -ItemType Directory -Path $session -ErrorAction Stop | Out-Null
        Write-Host "Camera frames for annotation: $session"
        $capture = Start-Job -FilePath (Join-Path $PSScriptRoot 'Record-C05-Camera.ps1') -ArgumentList $LocalPort,$session
    }
    & ssh -tt -o ConnectTimeout=7 -o ExitOnForwardFailure=yes -L $forward $hostName $remote
    if ($LASTEXITCODE -ne 0) {
        throw "C05 exited with code $LASTEXITCODE. Check the remote diagnostic above."
    }
} finally {
    if ($capture) {
        Stop-Job $capture
        Receive-Job $capture
        Remove-Job $capture
        $count = @(Get-ChildItem -LiteralPath $session -Filter '*.jpg').Count
        Write-Host "Saved $count camera frames in $session"
        if ($count -eq 0) { Write-Warning 'No camera frame was received.' }
        elseif (Test-Path (Join-Path $session 'dashboard.jsonl')) {
            & (Join-Path $env:USERPROFILE 'anaconda3/python.exe') -B (Join-Path $PSScriptRoot 'recorded_review.py') $session
            if (Test-Path (Join-Path $session 'camera-route.html')) {
                Write-Host "Camera, route and power replay: $session\camera-route.html"
            }
        }
    }
}
