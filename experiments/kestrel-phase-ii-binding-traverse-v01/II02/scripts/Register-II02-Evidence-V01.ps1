<#
.SYNOPSIS
  Prepare metadata-only II02 evidence registration inventory.
.DESCRIPTION
  Dry-run by default. Computes SHA-256 and byte length for the named local
  evidence. This session exposes only read-only Library tools, so -Register
  intentionally fails closed instead of using a legacy or custody route.
  If a future Worker route is available, credentials must be supplied through
  environment variables only and must never be printed or persisted.
#>
param([switch]$Register)

$ErrorActionPreference = 'Stop'
$heavy = 'D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02'
$pilot = Join-Path $heavy 'rcao_pilot\attempt-002'

$files = @(
    (Join-Path $PSScriptRoot '..\KESTREL-II02-SCIENTIST-HANDOFF-V01.md'),
    (Join-Path $PSScriptRoot '..\II02-SHA256-MANIFEST-V01.json'),
    (Join-Path $PSScriptRoot '..\II02-EXECUTION-CONTRACT-V01.json'),
    (Join-Path $PSScriptRoot '..\II02-RCAO-PILOT-SELECTION-V01.json'),
    (Join-Path $PSScriptRoot '..\II02-RCAO-PILOT-CONTRACT-V04.json'),
    (Join-Path $PSScriptRoot '..\II02-RCAO-TRAIN-LABELING-CONTRACT-V01.json'),
    (Join-Path $PSScriptRoot '..\II02-RCAO-TRAIN-LABEL-MANIFEST-V01.json'),
    (Join-Path $PSScriptRoot '..\II02-RCAO-DECISION-LOCK-V01.json'),
    (Join-Path $PSScriptRoot '..\II02-RCAO-DEV-SCORING-LOCK-V01.json'),
    (Join-Path $PSScriptRoot '..\src\apply_rcao_dev.py'),
    (Join-Path $PSScriptRoot '..\src\score_rcao_dev.py'),
    (Join-Path $PSScriptRoot '..\src\train_rcao_pilot.py'),
    (Join-Path $PSScriptRoot '..\receipts\II02-RCAO-PREFLIGHT-ATTEMPT-R01.json'),
    (Join-Path $PSScriptRoot '..\receipts\II02-RCAO-EXTRACTION-ATTEMPT-TRAINVAL-R01.json'),
    (Join-Path $PSScriptRoot '..\receipts\II02-RCAO-EXTRACTION-ATTEMPT-DEV-R01.json'),
    (Join-Path $pilot 'models\seed-101-pilot-50\TRAINING-RECEIPT.json'),
    (Join-Path $pilot 'models\seed-101-pilot-50\rcao.pt'),
    (Join-Path $pilot 'dev_continuity\seed-101\PREDICTION-MANIFEST.json'),
    (Join-Path $pilot 'decisions\seed-101\DECISION-MANIFEST.json'),
    (Join-Path $pilot 'scores\seed-101\II02-RCAO-DEV-SCORES-V01.json'),
    (Join-Path $pilot 'scores\seed-101\II02-RCAO-DEV-SCORING-RECEIPT-V01.json'),
    (Join-Path $heavy 'scores\II02-N1R-COMPARISON-V01.json'),
    (Join-Path $heavy 'scores\II02-RECORD-CONDITIONED-VIEW-SCORES-V02.json'),
    (Join-Path $heavy 'scores\II02-RECORD-LOCAL-BINDING-COVERAGE-V01.json'),
    ('D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\runs\IA05\scoring\D1-D3\IA05-D1-D3-SCORES.json')
)

if ($Register) {
    if (-not $env:KAMMI_URL -or -not $env:KAMMI_TOKEN -or -not $env:KAMMI_ACTOR) {
        throw 'No write attempted. A managed Worker route and its environment credentials are unavailable in this session.'
    }
    throw 'No write attempted. This session has no Worker write transport; do not substitute a legacy artifact CLI or custody route.'
}

foreach ($file in $files) {
    $resolved = [System.IO.Path]::GetFullPath($file)
    if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
        Write-Warning "missing: $resolved"
        continue
    }
    $item = Get-Item -LiteralPath $resolved
    $hash = (Get-FileHash -LiteralPath $resolved -Algorithm SHA256).Hash.ToLowerInvariant()
    [pscustomobject]@{ sha256 = $hash; bytes = $item.Length; path = $resolved }
}
'Dry run only. No content was uploaded and no Library write was attempted.'
