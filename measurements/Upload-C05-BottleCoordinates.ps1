$ErrorActionPreference = 'Stop'
$source = $PSScriptRoot
$jsonPath = Join-Path $source 'bottle-coordinates.json'
$csvPath = Join-Path $source 'bottle-coordinates-cm.csv'
$coordinates = Get-Content -Raw -LiteralPath $jsonPath | ConvertFrom-Json
if ($coordinates.bottles.Count -ne 24) { throw 'Expected 24 bottles.' }
$p16 = $coordinates.bottles | Where-Object id -eq 'P16'
if ($p16.x_cm -ne 51 -or $p16.y_cm -ne 112) { throw 'P16 coordinate mismatch.' }
$payload = @{
    'bottle-coordinates.json' = [Convert]::ToBase64String([IO.File]::ReadAllBytes($jsonPath))
    'bottle-coordinates-cm.csv' = [Convert]::ToBase64String([IO.File]::ReadAllBytes($csvPath))
} | ConvertTo-Json -Compress
$payload64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($payload))
$program = @'
import base64, datetime, hashlib, json, pathlib, os
files = json.loads(base64.b64decode('PAYLOAD'))
contents = {name: base64.b64decode(value) for name, value in files.items()}
coords = json.loads(contents['bottle-coordinates.json'].decode('utf-8-sig'))
assert len(coords['bottles']) == 24
p16 = next(b for b in coords['bottles'] if b['id'] == 'P16')
assert (p16['x_cm'], p16['y_cm']) == (51, 112)
stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
target = pathlib.Path.home() / 'c05-reference' / ('bottle-coordinates-' + stamp)
target.mkdir(parents=True, exist_ok=False)
for name, content in contents.items():
    path = target / name
    path.write_bytes(content)
    assert path.read_bytes() == content
    print(name, hashlib.sha256(content).hexdigest())
print('C05_COORDINATES_UPLOADED', target, 'P16=(51,112)cm')
print('Reference measurements saved. Runtime localization calibration requires matched observations.')
'@
$program = $program.Replace('PAYLOAD', $payload64)
$program64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($program))
$remote = "python3 -c `"import base64;exec(base64.b64decode('$program64'))`""
& ssh.exe -tt -o ConnectTimeout=7 -o NumberOfPasswordPrompts=3 -o StrictHostKeyChecking=yes tb3aerc@192.168.51.58 $remote
if ($LASTEXITCODE -ne 0) { throw "Coordinate upload failed with SSH exit $LASTEXITCODE" }
