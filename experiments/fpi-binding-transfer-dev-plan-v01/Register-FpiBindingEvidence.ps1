<#
Metadata-only handoff helper. Dry run by default. The raw row ledgers remain
local and are represented only by path, length and SHA-256 in the output.
If -Register is used, only the summary report is submitted as an artifact.
This is not a V3 Worker run/link receipt; that remains pending until the
managed Worker write route is exposed to this session.
#>
param([switch]$Register)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$run = 'D:\codex-runs\fpi-binding-transfer-dev-v01'
$files = @(
    (Join-Path $root 'PLAN.md'),
    (Join-Path $root 'DEVELOPMENT-REPORT.md'),
    (Join-Path $root 'replay.py'),
    (Join-Path $root 'analyze.py'),
    (Join-Path $root 'localization.py'),
    (Join-Path $root 'orientation.py'),
    (Join-Path $root 'rank.py'),
    (Join-Path $root 'test_binding.py'),
    (Join-Path $root 'REPLAY-PARITY.json'),
    (Join-Path $run 'replay-seed20261203.json'),
    (Join-Path $run 'replay-seed20261203-120.json'),
    (Join-Path $run 'replay-analysis-seed20261203-120.json'),
    (Join-Path $run 'replay-analysis-seed20261203-120-v02.json'),
    (Join-Path $run 'replay-analysis-seed20261203-120-v03.json'),
    (Join-Path $run 'replay-analysis-seed20261203-120-v04.json'),
    (Join-Path $run 'replay-analysis-seed20261203-120-v05.json'),
    (Join-Path $run 'replay-analysis-seed20261203-120-v06.json'),
    (Join-Path $run 'replay-analysis-seed20261203-120-v07.json'),
    (Join-Path $run 'localization-seed20261202.json'),
    (Join-Path $run 'localization-seed20261203.json'),
    (Join-Path $run 'orientation-seed20261202.json'),
    (Join-Path $run 'orientation-seed20261203.json'),
    (Join-Path $run 'rank-seed20261203.json')
)

foreach ($path in $files) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        "PENDING  $path"
        continue
    }
    $item = Get-Item -LiteralPath $path
    $digest = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    "{0}  {1}  {2}" -f $digest, $item.Length, $item.FullName
}

if ($Register) {
    if (-not $env:KAMMI_URL -or -not $env:KAMMI_TOKEN -or -not $env:KAMMI_ACTOR) {
        throw 'A managed Kammi write environment is required (values are never printed).'
    }
    $cli = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs-operational\bin\kammi.exe'
    if (-not (Test-Path -LiteralPath $cli -PathType Leaf)) { throw 'Kammi CLI unavailable.' }
    & $cli artifact (Join-Path $root 'DEVELOPMENT-REPORT.md') --kind fpi-binding-opened-development-summary --actor $env:KAMMI_ACTOR --json
    if ($LASTEXITCODE -ne 0) { throw 'Summary artifact submission failed.' }
    'Summary artifact submitted. V3 research run registration and lineage read-back remain pending.'
} else {
    'Dry run only. Raw row ledgers are local metadata references; no Library write occurred.'
}
