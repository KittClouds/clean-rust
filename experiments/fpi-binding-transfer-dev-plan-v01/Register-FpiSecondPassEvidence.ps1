<#
Metadata-only handoff helper for the FPI second-pass development run.
Dry-run by default. It hashes receipts and code locally; it does not upload
predictions, feature caches, source text, credentials, or model weights.
If -Register is explicitly used, only the summary report is submitted through
the local CLI. This does not create a V3 run record or lineage receipt.
#>
param([switch]$Register)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$run = 'D:\codex-runs\fpi-binding-transfer-dev-v03'
$failed = 'D:\codex-runs\fpi-binding-transfer-dev-v02\second-pass-v02-failure.json'
$files = @(
    (Join-Path $root 'SECOND-PASS-PLAN.md'),
    (Join-Path $root 'SECOND-PASS-RESULT-v03.md'),
    (Join-Path $root 'second_pass_v03.py'),
    (Join-Path $root 'second_pass_oof.py'),
    (Join-Path $root 'second_pass_metrics.py'),
    (Join-Path $root 'second_pass_rescore_v01.py'),
    (Join-Path $root 'test_second_pass_v03.py'),
    (Join-Path $root 'test_second_pass_rescore_v01.py'),
    (Join-Path $run 'second-pass-v03-input-manifest.json'),
    (Join-Path $run 'second-pass-v03.json'),
    (Join-Path $run 'second-pass-v03-rescore-v03.json'),
    $failed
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
    & $cli artifact (Join-Path $root 'SECOND-PASS-RESULT-v03.md') `
        --kind fpi-binding-second-pass-opened-development-summary `
        --actor $env:KAMMI_ACTOR --json
    if ($LASTEXITCODE -ne 0) { throw 'Summary artifact submission failed.' }
    'Summary submitted. V3 run registration and lineage read-back remain pending.'
} else {
    'Dry run only. No Library write occurred; raw predictions and caches remain local.'
}
