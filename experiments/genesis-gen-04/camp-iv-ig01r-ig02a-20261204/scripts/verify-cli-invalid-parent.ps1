param([Parameter(Mandatory = $true)][string]$Executable)

$ErrorActionPreference = 'Stop'
$root = 'C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-ig01r-ig02a-20261204'
$observations = Join-Path $root 'observations\phase-a-cli-sink'
$validRows = Join-Path $observations 'valid-output\ig02a-sink-smoke-synthetic-IDX-R0.jsonl'
$invalidParent = Join-Path $observations 'not-a-directory'
if (-not (Test-Path -LiteralPath $validRows -PathType Leaf)) { throw 'Prior actual-executable success output is missing.' }
New-Item -ItemType File -Force -Path $invalidParent | Out-Null
& $Executable --sink-smoke (Join-Path $invalidParent 'child') 2>$null
$invalidExit = $LASTEXITCODE
if ($invalidExit -eq 0) { throw 'CLI accepted an output parent that is a file.' }
[pscustomobject]@{
    schema = 'genesis.ig02a.cli-sink-check/v1'
    valid_invocation = 'pass; prior executable output reopened by path'
    invalid_parent_invocation = 'rejected'
    invalid_exit_code = $invalidExit
} | ConvertTo-Json -Compress
