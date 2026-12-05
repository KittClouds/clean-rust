param([Parameter(Mandatory = $true)][string]$Executable)

$ErrorActionPreference = 'Stop'
$root = 'C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-ig01r-ig02a-20261204'
$observations = Join-Path $root 'observations\phase-a-cli-sink'
$valid = Join-Path $observations 'valid-output'
$invalidParent = Join-Path $observations 'not-a-directory'

New-Item -ItemType Directory -Force -Path $observations | Out-Null
& $Executable --sink-smoke $valid
if ($LASTEXITCODE -ne 0) { throw "Valid output invocation failed: $LASTEXITCODE" }
$validRows = Join-Path $valid 'ig02a-sink-smoke-synthetic-r0.jsonl'
if (-not (Test-Path -LiteralPath $validRows -PathType Leaf)) { throw 'Valid CLI invocation did not create the durable row file.' }
New-Item -ItemType File -Force -Path $invalidParent | Out-Null
& $Executable --sink-smoke (Join-Path $invalidParent 'child') 2>$null
$invalidExit = $LASTEXITCODE
if ($invalidExit -eq 0) { throw 'CLI accepted an output parent that is a file.' }
[pscustomobject]@{
    schema = 'genesis.ig02a.cli-sink-check/v1'
    valid_invocation = 'pass'
    valid_output_file = $validRows
    invalid_parent_invocation = 'rejected'
    invalid_exit_code = $invalidExit
} | ConvertTo-Json -Compress
