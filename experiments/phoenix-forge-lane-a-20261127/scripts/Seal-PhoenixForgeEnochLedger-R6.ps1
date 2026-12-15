Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Write-NewJson([string]$Path, $Value) {
    $json = ConvertTo-Json -InputObject $Value -Depth 50
    $encoding = New-Object System.Text.UTF8Encoding($false)
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
        $bytes = $encoding.GetBytes($json + "`n")
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    }
    finally { $stream.Dispose() }
}

function Get-PropertyValue($Object, [string]$Name) {
    if ($null -eq $Object) { return $null }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return $property.Value
}

function Get-ReceiptSourceSha($Receipt) {
    $source = Get-PropertyValue $Receipt 'source'
    $corpus = Get-PropertyValue $Receipt 'corpus'
    if ($source -and (Get-PropertyValue $source 'sha256')) { return [string](Get-PropertyValue $source 'sha256') }
    if ($corpus -and (Get-PropertyValue $corpus 'sha256')) { return [string](Get-PropertyValue $corpus 'sha256') }
    if (Get-PropertyValue $Receipt 'source_sha256') { return [string](Get-PropertyValue $Receipt 'source_sha256') }
    return $null
}

function Get-ReceiptRetention($Receipt) {
    $retention = Get-PropertyValue $Receipt 'retention'
    $flags = Get-PropertyValue $Receipt 'retention_flags'
    if ($retention) { return $retention }
    if ($flags) { return $flags }
    return [ordered]@{}
}

function New-FileInventoryRow([string]$Path, [bool]$IncludeModifiedTime) {
    $item = Get-Item -LiteralPath $Path
    $row = [ordered]@{
        path = $Path
        bytes = [long]$item.Length
        sha256 = Get-Sha256 $Path
    }
    if ($IncludeModifiedTime) { $row.modified_utc = $item.LastWriteTimeUtc.ToString('o') }
    return $row
}

$root = Split-Path -Parent $PSScriptRoot
$r5Path = Join-Path $root 'FORGE_ENOCH_FOLLOW_ON_LEDGER_R5.json'
$outPath = Join-Path $root 'FORGE_ENOCH_FOLLOW_ON_LEDGER_R6.json'
if (Test-Path -LiteralPath $outPath) { throw "Refusing to overwrite immutable ledger: $outPath" }
if (-not (Test-Path -LiteralPath $r5Path -PathType Leaf)) { throw 'R5 snapshot is missing.' }
$r5Sha = Get-Sha256 $r5Path
$ledger = Get-Content -LiteralPath $r5Path -Raw | ConvertFrom-Json -ErrorAction Stop
$receiptDir = Join-Path $root 'receipts'
$logDir = Join-Path $root 'logs'

$receiptRows = @()
$statusCounts = [ordered]@{}
foreach ($file in (Get-ChildItem -LiteralPath $receiptDir -Filter '*.json' -File | Sort-Object Name)) {
    $receipt = $null
    try { $receipt = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -ErrorAction Stop } catch { }
    $receiptStatus = Get-PropertyValue $receipt 'status'
    $receiptSchema = Get-PropertyValue $receipt 'schema'
    $benchmarkId = Get-PropertyValue $receipt 'benchmark_id'
    $status = if ($receiptStatus) { [string]$receiptStatus } else { 'STATUS_UNRECORDED' }
    if (-not $statusCounts.Contains($status)) { $statusCounts[$status] = 0 }
    $statusCounts[$status] = [int]$statusCounts[$status] + 1
    $receiptRows += [ordered]@{
        path = 'receipts/' + $file.Name
        bytes = [long]$file.Length
        modified_utc = $file.LastWriteTimeUtc.ToString('o')
        sha256 = Get-Sha256 $file.FullName
        schema = if ($receiptSchema) { [string]$receiptSchema } else { $null }
        benchmark_id = if ($benchmarkId) { [string]$benchmarkId } else { $null }
        status = $status
        source_sha256 = if ($receipt) { Get-ReceiptSourceSha $receipt } else { $null }
        retention_flags = if ($receipt) { Get-ReceiptRetention $receipt } else { [ordered]@{} }
    }
}

$logRows = @()
if (Test-Path -LiteralPath $logDir -PathType Container) {
    foreach ($file in (Get-ChildItem -LiteralPath $logDir -File -Recurse | Sort-Object FullName)) {
        $row = New-FileInventoryRow $file.FullName $false
        $row.path = 'logs/' + $file.FullName.Substring($logDir.Length + 1)
        $logRows += $row
    }
}

$artifactRowsByPath = @{}
foreach ($oldRow in @($ledger.inventory.source_runner_and_documentation_artifacts)) {
    $path = [string]$oldRow.path
    $key = $path.ToLowerInvariant()
    $row = [ordered]@{}
    foreach ($property in $oldRow.PSObject.Properties) { $row[$property.Name] = $property.Value }
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        $item = Get-Item -LiteralPath $path
        $row.bytes = [long]$item.Length
        $row.sha256 = Get-Sha256 $path
        if ($row.Contains('available_at_recorded_path')) { $row.available_at_recorded_path = $true }
    }
    $artifactRowsByPath[$key] = $row
}

$currentArtifactPaths = @(
    (Join-Path $root 'README.md'),
    (Join-Path $root 'PLAN.md'),
    (Join-Path $root 'INFERENCE_OPTIMISATION_SKILL_ADAPTATION.md'),
    (Join-Path $root 'NEXT_RESEARCH_PASS.md'),
    (Join-Path $root 'f01-gpu\src\main.rs'),
    (Join-Path $root 'artifacts\forge-enoch-f01-gpu-mismatch-diagnostic-r1.exe'),
    (Join-Path $root 'scripts\Run-EnochF01-MismatchDiagnostic-Guarded-r03.ps1'),
    (Join-Path $root 'scripts\Run-EnochF01-MismatchDiagnostic-Guarded-r04.ps1'),
    (Join-Path $root 'scripts\Run-EnochF01-MismatchDiagnostic-Guarded-r05.ps1'),
    (Join-Path $root 'scripts\Seal-PhoenixForgeEnochLedger-R6.ps1'),
    (Join-Path $root 'FORGE_ENOCH_FOLLOW_ON_LEDGER_R1.json'),
    (Join-Path $root 'FORGE_ENOCH_FOLLOW_ON_LEDGER_R2.json'),
    (Join-Path $root 'FORGE_ENOCH_FOLLOW_ON_LEDGER_R3.json'),
    (Join-Path $root 'FORGE_ENOCH_FOLLOW_ON_LEDGER_R4.json'),
    (Join-Path $root 'FORGE_ENOCH_FOLLOW_ON_LEDGER_R5.json'),
    'D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\release\forge-enoch-f01-gpu.exe'
)
foreach ($path in $currentArtifactPaths) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
    $item = Get-Item -LiteralPath $path
    $absolute = $item.FullName
    $artifactRowsByPath[$absolute.ToLowerInvariant()] = [ordered]@{
        path = $absolute
        bytes = [long]$item.Length
        sha256 = Get-Sha256 $absolute
        available_at_recorded_path = $true
    }
}
$artifactRows = @($artifactRowsByPath.Values | Sort-Object { $_.path })

$diagPath = Join-Path $receiptDir 'forge-enoch-f01-gpu-mismatch-diagnostic-r5.json'
$resourcePath = Join-Path $receiptDir 'forge-enoch-f01-gpu-mismatch-diagnostic-r5-resource.json'
$bindingPath = Join-Path $receiptDir 'forge-enoch-f01-gpu-mismatch-diagnostic-r5-controller-binding.json'
$diag = Get-Content -LiteralPath $diagPath -Raw | ConvertFrom-Json -ErrorAction Stop
$resource = Get-Content -LiteralPath $resourcePath -Raw | ConvertFrom-Json -ErrorAction Stop
$binding = Get-Content -LiteralPath $bindingPath -Raw | ConvertFrom-Json -ErrorAction Stop
$point = $diag.protocol.points | Select-Object -First 1
$cpu = $point.cpu
$cuda = $point.cuda
$comparison = $point.comparison
$ratio = [double]$cpu.elapsed_micros / [double]$cuda.elapsed_micros

$ledger.schema = 'phoenix_forge_enoch_follow_on_ledger_v06'
$ledger.ledger_id = 'FORGE_ENOCH_FOLLOW_ON_LEDGER_R6'
$ledger.generated_utc = [DateTimeOffset]::UtcNow.ToString('o')
$ledger.supersedes_snapshot = 'FORGE_ENOCH_FOLLOW_ON_LEDGER_R5.json; R1 through R5 remain preserved unchanged'
$ledger | Add-Member -MemberType NoteProperty -Name supersedes_ledger_sha256 -Value $r5Sha -Force
$ledger.current_disposition = 'F01 mismatch diagnostic completed and the CUDA loader issue was fixed in the child environment; CPU/CUDA output parity still fails, so CUDA timing is not accepted. F03 CPU cache correctness and repeated edit performance remain passed; full parse-to-generation latency remains open. F02 batch output parity remains failed. F04-F06 remain evidence integration only. Current flight closed with next-pass gates documented; no production promotion.'

foreach ($entry in @{
    new_f01_mismatch_diagnostic_source_text_persisted = $false
    new_f01_mismatch_diagnostic_parsed_data_persisted = $false
    new_f01_mismatch_diagnostic_model_outputs_persisted = $false
    new_f01_mismatch_diagnostic_raw_logs_persisted = $false
    next_research_pass_contains_parsed_data = $false
}.GetEnumerator()) {
    $ledger.retention | Add-Member -MemberType NoteProperty -Name $entry.Key -Value $entry.Value -Force
}

$ledger.outcomes.cuda_mismatch_diagnostic = [ordered]@{
    status = 'DIAGNOSTIC_COMPLETE_CPU_CUDA_OUTPUT_MISMATCH'
    claim = 'Strict CUDA inference now initializes and runs, but output correctness is not qualified; timing is diagnostic only.'
    root_cause_r4 = 'Child process PATH omitted the staged CUDA 13/cuDNN 9 runtime DLL directories; cublasLt64_13.dll was unresolved.'
    repair_r5 = 'Added the staged runtime directories to the child-only PATH. Hashed all runtime DLLs before and after inference; pin set unchanged.'
    source_sha256 = [string]$diag.source.sha256
    frozen_b08_sha256 = [string]$diag.baseline.receipt_sha256
    runner_sha256 = [string]$binding.runner_sha256
    controller = 'scripts/Run-EnochF01-MismatchDiagnostic-Guarded-r05.ps1'
    controller_sha256 = [string]$binding.controller_sha256
    runtime = [string]$diag.model.runtime
    runtime_dependency_count = [int]$binding.runtime_dependency_count
    runtime_dependency_pins_sha256 = [string]$binding.runtime_dependency_pins_sha256
    engine_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5.json'
    engine_receipt_sha256 = Get-Sha256 $diagPath
    resource_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5-resource.json'
    resource_receipt_sha256 = Get-Sha256 $resourcePath
    start_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5-start.json'
    start_receipt_sha256 = Get-Sha256 (Join-Path $receiptDir 'forge-enoch-f01-gpu-mismatch-diagnostic-r5-start.json')
    controller_binding_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5-controller-binding.json'
    controller_binding_receipt_sha256 = Get-Sha256 $bindingPath
    attempts = @(
        [ordered]@{ run_id = 'r1'; status = 'DEFERRED_GPU_BUSY'; resource_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r1-resource.json' },
        [ordered]@{ run_id = 'r2'; status = 'DEFERRED_GPU_BUSY'; resource_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r2-resource.json' },
        [ordered]@{ run_id = 'r3'; status = 'FAIL_CONTROLLER_GPU_PROGRESS_REPORT'; failure_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r3-controller-failure.json' },
        [ordered]@{ run_id = 'r4'; status = 'FAIL_MISSING_CUDA13_DEPENDENCY'; engine_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r4.json'; resource_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r4-resource.json' },
        [ordered]@{ run_id = 'r5'; status = [string]$resource.status; engine_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5.json'; resource_receipt = 'receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5-resource.json' }
    )
    result = [ordered]@{
        cpu_mentions = [int]$cpu.output.count
        cuda_mentions = [int]$cuda.output.count
        exact_shared_identities = [int]$comparison.matched_identities
        cpu_only_identities = [int]$comparison.left_only.count
        cuda_only_identities = [int]$comparison.right_only.count
        shared_coordinate_label_set_disagreements = [int]$comparison.unmatched_span_alignment.shared_span_coordinates_with_label_disagreement
        unmatched_span_overlap_count = [int]$comparison.unmatched_span_alignment.left_unmatched_with_any_label_overlap
        both_match_frozen_b08 = [bool]($cpu.matches_frozen_b08 -and $cuda.matches_frozen_b08)
        cpu_elapsed_micros = [long]$cpu.elapsed_micros
        cuda_elapsed_micros = [long]$cuda.elapsed_micros
        single_run_timing_ratio_not_accepted_as_speed_win = [Math]::Round($ratio, 4)
        timing_gate = 'REJECTED: one cold pass, zero warmups, no repeated interleaved pairs, system-wide GPU utilization reached 57 percent'
        per_operator_placement = 'NOT_PROVEN_BY_THIS_RECEIPT'
        semantic_quality = 'NOT_EVALUATED'
    }
    resource_observations = [ordered]@{
        controller_status = [string]$resource.status
        free_ram_at_start_bytes = [long]$resource.system.free_ram_at_run_start_bytes
        peak_runner_working_set_bytes = [long]$resource.system.peak_runner_working_set_bytes
        peak_system_wide_gpu_utilization_percent = [int]$resource.gpu.system_wide_utilization_peak_during_inference
        peak_system_wide_gpu_memory_used_mib = [int]$resource.gpu.peak_memory_used_mib_during_run
        runtime_dependencies_unchanged = [bool]$resource.runtime_dependencies.unchanged_during_run
    }
}

$nextResearch = [ordered]@{
    status = 'DOCUMENTED_NOT_STARTED'
    agenda = 'NEXT_RESEARCH_PASS.md'
    scope = 'THE COMPLETE Enoch.txt only; parsed products remain transient'
    work_packages = @('adaptive inference', 'dependency-aware incremental compilation', 'heterogeneous CPU/GPU after correctness qualification', 'future KESTREL interface design only')
    production_promotion = $false
    corpus_expansion = $false
}
$ledger.outcomes | Add-Member -MemberType NoteProperty -Name next_research_pass -Value $nextResearch -Force

$ledger.inventory = [ordered]@{
    receipt_count = $receiptRows.Count
    status_counts = $statusCounts
    log_count = $logRows.Count
    artifact_count = $artifactRows.Count
    receipts = $receiptRows
    logs = $logRows
    source_runner_and_documentation_artifacts = $artifactRows
}

Write-NewJson $outPath $ledger
Write-Output ("Sealed {0}; receipts={1}; logs={2}; artifacts={3}; sha256={4}" -f (Split-Path -Leaf $outPath), $receiptRows.Count, $logRows.Count, $artifactRows.Count, (Get-Sha256 $outPath))
