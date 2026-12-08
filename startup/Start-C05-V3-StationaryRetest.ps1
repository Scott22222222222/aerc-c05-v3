[CmdletBinding()]
param([switch] $PlanOnly)

$ErrorActionPreference = 'Stop'
$diagnostic = Join-Path $PSScriptRoot 'stationary-discovery-diagnostic.py'
$pythonBase64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(([IO.File]::ReadAllText($diagnostic) -replace "`r", '')))
$launch = @'
set -e
snapshot=$(docker top humble -eo pid,args)
if printf '%s\n' "$snapshot" | grep -Eq '(^|[ /])(operator_run\.py|c05_start\.py|c05\.live|diamond_watch\.py|teleop_keyboard|reviewed-full-race)([[:space:]]|$)'; then
    echo 'Another C05 task is active; stationary retest cancelled.' >&2
    exit 7
fi
exec bash "$HOME/c05-start-v3.sh" --stationary-retest "$1"
'@
$shellBase64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($launch -replace "`r", '')))
$remote = "source <(printf %s $shellBase64 | base64 -d) $pythonBase64"
if ($PlanOnly) {
    Write-Output $launch
    return
}

Write-Host 'Stationary V3 preview: http://127.0.0.1:8789/'
Write-Host 'Open the preview when the SSH terminal reports Browser dashboard.'
$sshLog = Join-Path $PSScriptRoot 'stationary-retest-ssh.log'
& ssh -E $sshLog -tt -o ConnectTimeout=7 -o ExitOnForwardFailure=yes -L '127.0.0.1:8789:127.0.0.1:8787' 'tb3aerc@192.168.51.58' $remote
$exitCode = $LASTEXITCODE
if ($exitCode -ne 0) {
    throw "V3 stationary retest exited with code $exitCode. See the terminal and $sshLog."
}
