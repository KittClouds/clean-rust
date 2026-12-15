<#
.SYNOPSIS
  Dry-run-by-default registration of the safe II01 I5 summary and method evidence.
.DESCRIPTION
  Uses the existing Kammi artifact CLI only when explicitly passed -Register.
  Never prints or stores credentials. Prediction JSONL files, source text,
  targets, features, checkpoints, and other heavy artifacts are intentionally
  excluded; their local hashes are listed in the handoff manifest.
#>
param([switch]$Register)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$kammi = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs-operational\bin\kammi.exe'

$evidence = @(
    @{ Path = 'II01-I5-AMBIGUITY-INTERFACE-DISPOSITION-V01.md'; Kind = 'kestrel-ii01-i5-scientist-handoff' },
    @{ Path = 'II01-I5-DOWNSTREAM-SCORING-CONTRACT-V02.json'; Kind = 'kestrel-ii01-i5-scoring-contract' },
    @{ Path = 'II01-I5-DOWNSTREAM-SCORING-ATTEMPT-R01-FAILED.json'; Kind = 'kestrel-ii01-i5-failed-scoring-attempt' },
    @{ Path = 'II01-I5-DOWNSTREAM-ATTEMPT-R06-PARTIAL-MANIFEST.json'; Kind = 'kestrel-ii01-i5-failed-inference-attempt' },
    @{ Path = 'II01-I5-HANDOFF-SHA256-MANIFEST-V01.json'; Kind = 'kestrel-ii01-i5-evidence-manifest' },
    @{ Path = 'src\score_i5_downstream.py'; Kind = 'kestrel-ii01-i5-scoring-code' },
    @{ Path = 'src\assemble_i5_downstream_manifest.py'; Kind = 'kestrel-ii01-i5-manifest-recovery-code' }
)

# Safe outputs live on the heavy drive, outside the source tree; register only
# if the CLI's approved path allowlist accepts them. This script deliberately
# does not copy or package any prediction or target content.
$heavyEvidence = @(
    @{ Path = 'D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\scores\II01-I5-DOWNSTREAM-COMPARISON-V02.json'; Kind = 'kestrel-ii01-i5-aggregate-score' },
    @{ Path = 'D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\predictions\I5\downstream-64\attempt-003\II01-I5-DOWNSTREAM-MANIFEST.json'; Kind = 'kestrel-ii01-i5-prediction-manifest' }
)

if ($Register) {
    if (-not $env:KAMMI_URL -or -not $env:KAMMI_TOKEN -or -not $env:KAMMI_ACTOR) {
        throw 'Set KAMMI_URL, KAMMI_TOKEN and KAMMI_ACTOR in the environment first; values are never echoed.'
    }
    if (-not (Test-Path -LiteralPath $kammi)) { throw "Approved Kammi CLI not found: $kammi" }
}

foreach ($item in $evidence) {
    $file = Join-Path $root $item.Path
    if (-not (Test-Path -LiteralPath $file)) { Write-Warning "missing (skipped): $($item.Path)"; continue }
    $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    "{0}  {1}  [{2}]" -f $hash, $item.Path, $item.Kind
    if ($Register) {
        & $kammi artifact $file --kind $item.Kind --actor $env:KAMMI_ACTOR --json
        if ($LASTEXITCODE -ne 0) { throw "registration failed: $($item.Path)" }
    }
}

foreach ($item in $heavyEvidence) {
    $file = $item.Path
    if (-not (Test-Path -LiteralPath $file)) { Write-Warning "missing (skipped): $file"; continue }
    $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    "{0}  {1}  [{2}]" -f $hash, $file, $item.Kind
    if ($Register) {
        & $kammi artifact $file --kind $item.Kind --actor $env:KAMMI_ACTOR --json
        if ($LASTEXITCODE -ne 0) { throw "registration failed: $file" }
    }
}

if (-not $Register) { 'Dry run only. No Library writes were attempted. Re-run with -Register only through an authorized Worker route.' }
