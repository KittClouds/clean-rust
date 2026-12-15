<#
.SYNOPSIS
  Dry-run-by-default registration of the II01 identity/decision reconciliation.
.DESCRIPTION
  Registers only safe summary, code, and score-manifest evidence if explicitly
  run with -Register through an approved Worker route. No credentials are read
  from files, echoed, or stored. No prediction, target, feature, or checkpoint
  payload is included in this manifest.
#>
param([switch]$Register)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$kammi = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs-operational\bin\kammi.exe'
$items = @(
    @{ Path = 'II01-IDENTITY-DECISION-RECONCILIATION-V01.md'; Kind = 'kestrel-ii01-reconciliation-handoff' },
    @{ Path = 'II01-N0-N1-I4-RECORD-IDENTITY-DIAGNOSTIC-V01.json'; Kind = 'kestrel-ii01-identity-oracle-diagnostic' },
    @{ Path = 'II01-I4-RELATION-RECORD-TRANSITIONS-V01.json'; Kind = 'kestrel-ii01-relation-record-transition-diagnostic' },
    @{ Path = 'src\analyze_n0_n1_and_i4_record_identity_v01.py'; Kind = 'kestrel-ii01-analysis-code' },
    @{ Path = 'src\analyze_i4_relation_record_transitions_v01.py'; Kind = 'kestrel-ii01-analysis-code' },
    @{ Path = 'II01-RECONCILIATION-SHA256-MANIFEST-V01.json'; Kind = 'kestrel-ii01-evidence-manifest' }
)
$external = @(
    @{ Path = 'D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\runs\IA05\scoring\D1-D3\IA05-D1-D3-SCORES.json'; Kind = 'kestrel-ia05-gold-upstream-score-atlas' },
    @{ Path = 'D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\scores\II01-I4-DOWNSTREAM-COMPARISON-V03.json'; Kind = 'kestrel-ii01-i4-score-atlas' },
    @{ Path = 'D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\scores\II01-I5-AMBIGUITY-PRESERVATION-ATLAS-V01.json'; Kind = 'kestrel-ii01-i5-local-global-atlas' },
    @{ Path = 'D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\scores\II01-I5-DOWNSTREAM-COMPARISON-V02.json'; Kind = 'kestrel-ii01-i5-downstream-score' }
)

if ($Register) {
    if (-not $env:KAMMI_URL -or -not $env:KAMMI_TOKEN -or -not $env:KAMMI_ACTOR) {
        throw 'Set KAMMI_URL, KAMMI_TOKEN and KAMMI_ACTOR in the environment; values are never echoed.'
    }
    if (-not (Test-Path -LiteralPath $kammi)) { throw "Approved Kammi CLI not found: $kammi" }
}

foreach ($item in $items) {
    $file = Join-Path $root $item.Path
    if (-not (Test-Path -LiteralPath $file)) { Write-Warning "missing (skipped): $($item.Path)"; continue }
    $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    "{0}  {1}  [{2}]" -f $hash, $item.Path, $item.Kind
    if ($Register) {
        & $kammi artifact $file --kind $item.Kind --actor $env:KAMMI_ACTOR --json
        if ($LASTEXITCODE -ne 0) { throw "registration failed: $($item.Path)" }
    }
}
foreach ($item in $external) {
    if (-not (Test-Path -LiteralPath $item.Path)) { Write-Warning "missing (skipped): $($item.Path)"; continue }
    $hash = (Get-FileHash -LiteralPath $item.Path -Algorithm SHA256).Hash.ToLowerInvariant()
    "{0}  {1}  [{2}]" -f $hash, $item.Path, $item.Kind
    if ($Register) {
        & $kammi artifact $item.Path --kind $item.Kind --actor $env:KAMMI_ACTOR --json
        if ($LASTEXITCODE -ne 0) { throw "registration failed: $($item.Path)" }
    }
}
if (-not $Register) { 'Dry run only. No Library writes were attempted.' }
