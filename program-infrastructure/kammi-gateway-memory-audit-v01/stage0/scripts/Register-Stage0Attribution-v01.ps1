<#
.SYNOPSIS
  Dry-run-by-default metadata registration for the Stage 0 open-generation addendum.
.DESCRIPTION
  Prints local SHA-256 values. With -Register, uses the existing Kammi CLI and
  the caller's environment-scoped Worker credentials. Never reads, prints, or
  stores credential values. The registered items contain only measurements,
  code references, and probe source; no corpus text or parsed payload.
#>
param([switch]$Register)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$kammi = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs-operational\bin\kammi.exe'

$evidence = @(
    @{ Path = 'OPEN-GENERATION-OWNERSHIP-ATTRIBUTION-v01.md'; Kind = 'stage0-memory-attribution-report' },
    @{ Path = 'OPEN-GENERATION-OWNERSHIP-ATTRIBUTION-RECEIPT-v01.json'; Kind = 'stage0-memory-attribution-receipt' },
    @{ Path = 'diagnostics\open-generation-attribution\src\main.rs'; Kind = 'stage0-memory-attribution-probe-source' }
)

foreach ($item in $evidence) {
    $file = Join-Path $root $item.Path
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Required registration artifact is missing: $($item.Path)"
    }
    $sha = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    '{0}  {1}  [{2}]' -f $sha, $item.Path, $item.Kind
}

if (-not $Register) {
    'Dry run only. Add -Register to submit artifact metadata through the existing Worker CLI.'
    return
}

if (-not $env:KAMMI_URL -or -not $env:KAMMI_TOKEN -or -not $env:KAMMI_ACTOR) {
    throw 'Set KAMMI_URL, KAMMI_TOKEN, and KAMMI_ACTOR in the process environment first. Values are not echoed.'
}
if (-not (Test-Path -LiteralPath $kammi -PathType Leaf)) {
    throw 'The existing Kammi CLI was not found at its configured path.'
}

foreach ($item in $evidence) {
    $file = Join-Path $root $item.Path
    & $kammi artifact $file --kind $item.Kind --actor $env:KAMMI_ACTOR --json | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "Worker registration failed for $($item.Path); no automatic retry was attempted."
    }
}
