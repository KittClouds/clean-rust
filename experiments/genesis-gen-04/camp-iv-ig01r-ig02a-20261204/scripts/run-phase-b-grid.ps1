param(
    [Parameter(Mandatory = $true)][ValidateSet('longprose', 'scale')][string]$Dataset,
    [Parameter(Mandatory = $true)][string]$Attempt
)

$ErrorActionPreference = 'Stop'
$root = 'C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-ig01r-ig02a-20261204'
$bin = Join-Path $root 'diagnostics\bin'
$outRoot = Join-Path $root (Join-Path 'observations\phase-b' $Dataset)
$ledger = Join-Path $root 'receipts\phase-b-arm-events.jsonl'
$labels = @('r0', 'p0', 'p1', 'p2')
$executables = @{
    r0 = (Join-Path $bin 'ig02a-r0.exe')
    p0 = (Join-Path $bin 'ig02a-p0.exe')
    p1 = (Join-Path $bin 'ig02a-p1.exe')
    p2 = (Join-Path $bin 'ig02a-p2.exe')
}
$expected = if ($Dataset -eq 'longprose') { 36 } else { 200 }
$reference = $null
$events = [System.Collections.Generic.List[object]]::new()

function Read-ObservationSet([string]$Directory, [string]$Layout) {
    $path = Get-ChildItem -LiteralPath $Directory -Filter "*-$Layout.jsonl" -File | Select-Object -ExpandProperty FullName -First 1
    if (-not $path) { throw "Missing finalized observation file for $Layout in $Directory" }
    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($line in [IO.File]::ReadLines($path)) { $records.Add(($line | ConvertFrom-Json)) }
    $last = $records[$records.Count - 1]
    if ($records.Count -ne ($expected + 2)) { throw "Expected header + $expected observations + completion; found $($records.Count) in $path" }
    if ($records[0].record_type -ne 'header' -or $last.record_type -ne 'complete') { throw "Missing header or completion record in $path" }
    if ($last.observed_records -ne $expected) { throw "Completion count mismatch in $path" }
    return [pscustomobject]@{ path = $path; records = $records }
}

function Exact-Projection($record) {
    return [ordered]@{
        sequence = $record.sequence
        query_sha256 = $record.query_sha256
        status = $record.status
        refusal = $record.refusal
        candidate_count = $record.candidate_count
        candidate_snapshot_id_score_bits = $record.candidate_snapshot_id_score_bits
        menu_ids = $record.menu_ids
        delivered_ids = $record.delivered_ids
    } | ConvertTo-Json -Depth 32 -Compress
}

New-Item -ItemType Directory -Force -Path $outRoot | Out-Null
foreach ($label in $labels) {
    $layout = switch ($label) { r0 { 'IDX-R0' } p0 { 'IDX-P0' } p1 { 'IDX-P1' } p2 { 'IDX-P2' } }
    $armId = "$Attempt-$Dataset-$label"
    $armDir = Join-Path $outRoot $label
    New-Item -ItemType Directory -Force -Path $armDir | Out-Null
    $started = [DateTime]::UtcNow.ToString('o')
    & $executables[$label] $Dataset $armId $armDir
    $childExit = $LASTEXITCODE
    $event = [ordered]@{
        schema = 'genesis.ig02a.phase-b-arm-event/v1'
        attempt_id = $armId; dataset = $Dataset; layout = $layout
        started_at_utc = $started; ended_at_utc = [DateTime]::UtcNow.ToString('o')
        child_exit_code = $childExit; expected_query_invocations = $expected
        arm_state = if ($childExit -eq 0) { 'execution_complete' } else { 'execution_failed' }
        comparison_to_r0 = if ($label -eq 'r0') { 'reference' } else { 'not_run' }
    }
    if ($childExit -ne 0) {
        $events.Add($event)
        [IO.File]::AppendAllText($ledger, (($event | ConvertTo-Json -Depth 16 -Compress) + "`n"))
        throw "Arm $layout failed with exit $childExit; stop this population only."
    }
    $loaded = Read-ObservationSet $armDir $layout
    $summaryPath = Get-ChildItem -LiteralPath $armDir -Filter "*-summary.json" -File | Select-Object -ExpandProperty FullName -First 1
    if (-not $summaryPath) { throw "Missing summary for $layout" }
    $summary = Get-Content -LiteralPath $summaryPath -Raw | ConvertFrom-Json
    if ($summary.actual_query_invocations -ne $expected -or $summary.expected_queries -ne $expected) {
        throw "Actual query invocation count mismatch for $layout"
    }
    $event.observation_path = $loaded.path
    $event.summary_path = $summaryPath
    $event.actual_query_invocations = $summary.actual_query_invocations
    $event.observation_sha256 = $summary.observations.sha256
    $event.executable_sha256 = $summary.identity.executable_sha256
    if ($label -eq 'r0') {
        $reference = $loaded.records
    } else {
        if ($null -eq $reference) { throw 'Candidate arm started without a completed R0 reference.' }
        $cand = $loaded.records
        for ($i = 1; $i -le $expected; $i++) {
            if ((Exact-Projection $reference[$i]) -cne (Exact-Projection $cand[$i])) {
                $event.arm_state = 'comparison_mismatch'
                $event.comparison_to_r0 = 'fail'
                $event.mismatch_sequence = $i - 1
                $events.Add($event)
                [IO.File]::AppendAllText($ledger, (($event | ConvertTo-Json -Depth 16 -Compress) + "`n"))
                throw "Exact comparison mismatch: $layout versus R0 at sequence $($i - 1); stop this population only."
            }
        }
        $event.comparison_to_r0 = 'exact_observed_projection_parity'
    }
    $events.Add($event)
    [IO.File]::AppendAllText($ledger, (($event | ConvertTo-Json -Depth 16 -Compress) + "`n"))
}
[pscustomobject]@{
    schema = 'genesis.ig02a.phase-b-comparison/v1'
    attempt = $Attempt; dataset = $Dataset; expected_per_layout = $expected
    layouts = $labels.Count; total_query_invocations = $expected * $labels.Count
    order = $labels; disposition = 'all observed projections compared exactly to R0'
    timing_interpretation = 'diagnostic single pass only; no performance qualification'
} | ConvertTo-Json -Depth 8
