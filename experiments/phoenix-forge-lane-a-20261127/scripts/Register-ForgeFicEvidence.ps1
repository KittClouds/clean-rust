<#
.SYNOPSIS
  Registers the Forge reactive-compiler (FIC) evidence in the Kammi Library.

.DESCRIPTION
  Run by the owner or Chief Kammi with their own credentials already in the
  environment (KAMMI_URL, KAMMI_TOKEN, KAMMI_ACTOR). This script never reads,
  prints or stores a token. Every file registered is a metadata-only receipt
  or design document; none contains Enoch text, mention surfaces or parsed
  products. Each file's SHA-256 is printed before registration so the
  registered bytes can be matched to the hashes in the handoff.

  Dry run by default; pass -Register to perform the writes.
#>
param([switch]$Register)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$kammi = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs-operational\bin\kammi.exe'

$evidence = @(
    @{ Path = 'FORGE_INCREMENTAL_COMPILER_DESIGN_R1.md';                     Kind = 'forge-fic-design' },
    @{ Path = 'FORGE_FIC_EVIDENCE_R1.md';                                    Kind = 'forge-fic-evidence-summary' },
    @{ Path = 'receipts\forge-fic01-ner-foundation-r1.json';                 Kind = 'forge-fic-receipt' },
    @{ Path = 'receipts\forge-fic02-fic03a-identity-reactive-r1.json';       Kind = 'forge-fic-receipt-failed-attempt' },
    @{ Path = 'receipts\forge-fic02-fic03a-identity-reactive-r2.json';       Kind = 'forge-fic-receipt' },
    @{ Path = 'receipts\forge-fic03-substrate-separability-r1.json';         Kind = 'forge-fic-receipt' },
    @{ Path = 'receipts\forge-fic04-correctness-r1.json';                    Kind = 'forge-fic-receipt' },
    @{ Path = 'receipts\forge-fic05-shadow-r1.json';                         Kind = 'forge-fic-receipt-superseded-measurement' },
    @{ Path = 'receipts\forge-fic05-shadow-r2.json';                         Kind = 'forge-fic-receipt' }
)

foreach ($item in $evidence) {
    $file = Join-Path $root $item.Path
    if (-not (Test-Path -LiteralPath $file)) { Write-Warning "missing (skipped): $($item.Path)"; continue }
    $sha = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    "{0}  {1}  [{2}]" -f $sha, $item.Path, $item.Kind
    if ($Register) {
        if (-not $env:KAMMI_TOKEN -or -not $env:KAMMI_ACTOR) { throw 'Set KAMMI_URL, KAMMI_TOKEN and KAMMI_ACTOR first (not echoed).' }
        & $kammi artifact $file --kind $item.Kind --actor $env:KAMMI_ACTOR --json
        if ($LASTEXITCODE -ne 0) { throw "registration failed: $($item.Path)" }
    }
}
if (-not $Register) { 'Dry run only. Re-run with -Register to write these artifacts to the Library.' }
