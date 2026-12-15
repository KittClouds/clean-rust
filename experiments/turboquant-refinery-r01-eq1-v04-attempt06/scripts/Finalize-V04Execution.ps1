param(
    [Parameter(Mandatory=$true)][string]$FreezeManifestPath,
    [Parameter(Mandatory=$true)][string]$FreezeReceiptPath,
    [Parameter(Mandatory=$true)][string]$OutputPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Read-JsonLines([string]$Path) {
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($line in Get-Content -LiteralPath $Path) {
        if (![string]::IsNullOrWhiteSpace($line)) { $items.Add(($line | ConvertFrom-Json -AsHashtable)) }
    }
    $items.ToArray()
}

function Get-Median([double[]]$Values) {
    if ($Values.Count -eq 0) { throw 'Cannot calculate a median over an empty set.' }
    $sorted = @($Values | Sort-Object)
    if ($sorted.Count % 2) { return [double]$sorted[[int][Math]::Floor($sorted.Count / 2)] }
    return ([double]$sorted[$sorted.Count / 2 - 1] + [double]$sorted[$sorted.Count / 2]) / 2.0
}

function Compare-Domain([string[]]$Expected,[object[]]$Records,[scriptblock]$KeySelector,[string]$Label) {
    $expectedSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($key in $Expected) { if (!$expectedSet.Add([string]$key)) { throw "$Label frozen domain contains a duplicate identity: $key" } }
    $observedSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $duplicates = 0
    foreach ($record in $Records) { if (!$observedSet.Add([string](& $KeySelector $record))) { $duplicates++ } }
    $missing = @($expectedSet | Where-Object { !$observedSet.Contains($_) })
    $extra = @($observedSet | Where-Object { !$expectedSet.Contains($_) })
    [ordered]@{expected=$expectedSet.Count;observed=$Records.Count;unique=$observedSet.Count;duplicate=$duplicates;missing=$missing.Count;extra=$extra.Count;status=if($duplicates -eq 0 -and $missing.Count -eq 0 -and $extra.Count -eq 0){'PASS'}else{'FAIL'};missing_examples=@($missing|Select-Object -First 10);extra_examples=@($extra|Select-Object -First 10)}
}

function Assert-PairParity([object[]]$Records,[scriptblock]$PairKey,[string]$Label,[scriptblock]$ValueSelector) {
    $failures = [System.Collections.Generic.List[string]]::new()
    foreach ($group in ($Records | Group-Object { & $PairKey $_ })) {
        if ($group.Count -ne 2) { $failures.Add("$($group.Name): expected two treatments, found $($group.Count)"); continue }
        if ([string](& $ValueSelector $group.Group[0]) -cne [string](& $ValueSelector $group.Group[1])) { $failures.Add([string]$group.Name) }
    }
    [ordered]@{label=$Label;pair_count=($Records.Count/2);failures=$failures.Count;failure_examples=@($failures|Select-Object -First 10);status=if($failures.Count -eq 0){'PASS'}else{'FAIL'}}
}

function Write-NewJson([string]$Path,$Value) {
    if (Test-Path -LiteralPath $Path) { throw "Refusing to overwrite finalizer: $Path" }
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $Value -Depth 48) + "`n")
    $stream = [IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
}

$manifestPath = [IO.Path]::GetFullPath($FreezeManifestPath)
$root = [IO.Path]::GetFullPath([string](Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable).experiment_root)
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
$freezeAHash = Get-Sha256 $manifestPath
$freezeAReceipt = Get-Content -LiteralPath $FreezeReceiptPath -Raw | ConvertFrom-Json -AsHashtable
if ([string]$freezeAReceipt.status -cne 'SEALED' -or [string]$freezeAReceipt.freeze_manifest_sha256 -cne $freezeAHash) { throw 'Freeze A receipt does not bind the current manifest.' }
$freezeBReceiptPath = Join-Path $root 'evidence\freeze-b-v04-receipt.json'
$freezeBReceipt = Get-Content -LiteralPath $freezeBReceiptPath -Raw | ConvertFrom-Json -AsHashtable
$freezeBManifestPath = [IO.Path]::GetFullPath([string]$freezeBReceipt.freeze_b_manifest_path)
$freezeBHash = Get-Sha256 $freezeBManifestPath
if ([string]$freezeBReceipt.status -cne 'SEALED' -or [string]$freezeBReceipt.freeze_a_manifest_sha256 -cne $freezeAHash -or [string]$freezeBReceipt.freeze_b_manifest_sha256 -cne $freezeBHash) { throw 'Freeze B does not bind to Freeze A or its manifest hash.' }
$freezeB = Get-Content -LiteralPath $freezeBManifestPath -Raw | ConvertFrom-Json -AsHashtable
if ([string]$freezeB.freeze_a_manifest_sha256 -cne $freezeAHash) { throw 'Freeze B manifest has the wrong Freeze A parent.' }
$checker = Join-Path $root 'scripts\Test-FrozenInventory-v04.ps1'
$inventory = (& $checker -FreezeManifestPath $manifestPath) | ConvertFrom-Json -AsHashtable
$inputStatus = if ([string]$inventory.status -ceq 'PASS') { 'PASS' } else { 'FAIL' }

$commandResults = [System.Collections.Generic.List[object]]::new()
$requiredCommandIds=@('guard-probe-v05','build-runner-v04','build-alloc-v04','archive-executables-v04','test-candidate-contracts-v04','test-candidate-allocations-v04','test-reference-contracts-v04','test-reference-allocations-v04','test-harness-v04','verify-v04','timing-v04','allocations-v04','lifecycle-v04','phases-v04','process-memory-v04')
foreach ($commandId in $requiredCommandIds) {
    $matchingPlans=@($manifest.execution.commands|Where-Object{[string]$_.command_id -ceq $commandId})
    if($matchingPlans.Count -ne 1){throw "Required frozen command is absent or duplicated: $commandId"}
    $plan=$matchingPlans[0]
    $relative = [string]$plan.command_receipt_path
    $path = [IO.Path]::GetFullPath((Join-Path $root $relative.Replace('/',[IO.Path]::DirectorySeparatorChar)))
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required command receipt is missing: $relative" }
    $receipt = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
    if ([string]$receipt.command_id -cne [string]$plan.command_id) { throw "Command receipt identity mismatch: $relative" }
    $commandResults.Add([ordered]@{command_id=[string]$plan.command_id;status=[string]$receipt.status;receipt_path=$relative;receipt_sha256=(Get-Sha256 $path);wrapper_exit_code=$receipt.wrapper_exit_code})
}
$failedCommands = @($commandResults | Where-Object { $_.status -cne 'PASS' })

$evidence = Join-Path $root 'evidence'
$domain = Get-Content -LiteralPath (Join-Path $evidence 'domain-manifest-v04.json') -Raw | ConvertFrom-Json -AsHashtable
$sourceManifestPath=Join-Path $evidence 'source-manifest-clean-v04.json'
$sourceManifest=Get-Content -LiteralPath $sourceManifestPath -Raw|ConvertFrom-Json -AsHashtable
$timing = @(Read-JsonLines (Join-Path $evidence 'raw\timing-v04.jsonl'))
$allocation = @(Read-JsonLines (Join-Path $evidence 'raw\allocations-v04.jsonl'))
$lifecycle = @(Read-JsonLines (Join-Path $evidence 'raw\lifecycle-v04.jsonl'))
$phases = @(Read-JsonLines (Join-Path $evidence 'raw\phases-v04.jsonl'))
$memory = Get-Content -LiteralPath (Join-Path $evidence 'raw\memory-v04.json') -Raw | ConvertFrom-Json -AsHashtable
$verificationPath = Join-Path $evidence 'receipts\verification-v04.json'
$verification = Get-Content -LiteralPath $verificationPath -Raw | ConvertFrom-Json -AsHashtable
$timingExpected = @($domain.timing_identities | Where-Object { $_.StartsWith('measure|',[StringComparison]::Ordinal) })
$timingCoverage = Compare-Domain $timingExpected $timing { param($r) 'measure|{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $r.fixture_geometry,$r.fixture_rows,$r.dimension,$r.bits,$r.workers,$r.repetition,$r.treatment } 'timing'
$allocationCoverage = Compare-Domain @($domain.allocation_identities) $allocation { param($r) '{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $r.fixture_geometry,$r.rows,$r.dimension,$r.bits,$r.workers,$r.repetition,$r.treatment } 'allocation'
$lifecycleCoverage = Compare-Domain @($domain.lifecycle_identities) $lifecycle { param($r) '{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $r.geometry,$r.rows,$r.dimension,$r.bits,$r.workers,$r.repetition,$r.treatment } 'lifecycle'
$timingParity = Assert-PairParity $timing { param($r) '{0}|{1}|{2}|{3}|{4}|{5}' -f $r.fixture_geometry,$r.fixture_rows,$r.dimension,$r.bits,$r.workers,$r.repetition } 'timing output state' { param($r) $r.output.state_blake3 }
$allocationParity = Assert-PairParity $allocation { param($r) '{0}|{1}|{2}|{3}|{4}|{5}' -f $r.fixture_geometry,$r.rows,$r.dimension,$r.bits,$r.workers,$r.repetition } 'allocation output state' { param($r) $r.output.state_blake3 }
$lifecycleParity = Assert-PairParity $lifecycle { param($r) '{0}|{1}|{2}|{3}|{4}|{5}' -f $r.geometry,$r.rows,$r.dimension,$r.bits,$r.workers,$r.repetition } 'lifecycle output artifact' { param($r) "{0}|{1}" -f $r.artifact_blake3,$r.artifact_bytes }
$timingPairs = @{}
foreach ($record in $timing) {
    $cell = '{0}|{1}|{2}|{3}|{4}' -f $record.fixture_geometry,$record.fixture_rows,$record.dimension,$record.bits,$record.workers
    if (!$timingPairs.ContainsKey($cell)) { $timingPairs[$cell]=[ordered]@{baseline=[System.Collections.Generic.List[double]]::new();direct=[System.Collections.Generic.List[double]]::new()} }
    if ($record.treatment -eq 'ENC-BASELINE') { $timingPairs[$cell].baseline.Add([double]$record.elapsed_ns) }
    elseif ($record.treatment -eq 'ENC-DIRECT') { $timingPairs[$cell].direct.Add([double]$record.elapsed_ns) }
}
$cellLatencyRatios = [System.Collections.Generic.List[double]]::new()
$timingCellDetails = [System.Collections.Generic.List[object]]::new()
$cellsSlower=0;$cellsFaster=0;$aggregateBaseline=0.0;$aggregateDirect=0.0
foreach ($cell in $timingPairs.Keys) {
    $b=Get-Median ([double[]]$timingPairs[$cell].baseline.ToArray());$d=Get-Median ([double[]]$timingPairs[$cell].direct.ToArray())
    if ($b -le 0 -or $timingPairs[$cell].baseline.Count -ne $timingPairs[$cell].direct.Count) { throw "Invalid timing pair cell: $cell" }
    $ratio=$d/$b;$cellLatencyRatios.Add($ratio);if($ratio -gt 1){$cellsSlower++}elseif($ratio -lt 1){$cellsFaster++}
    $parts=$cell.Split('|')
    $timingCellDetails.Add([ordered]@{geometry=$parts[0];rows=[int]$parts[1];dimension=[int]$parts[2];bits=[int]$parts[3];workers=[int]$parts[4];baseline_median_ns=$b;direct_median_ns=$d;direct_to_baseline_ratio=[Math]::Round($ratio,8);latency_change_percent=[Math]::Round(100.0*($ratio-1.0),4)})
    $aggregateBaseline += ($timingPairs[$cell].baseline | Measure-Object -Sum).Sum
    $aggregateDirect += ($timingPairs[$cell].direct | Measure-Object -Sum).Sum
}
$allocationCells=@{}
foreach($record in $allocation){
    $cell='{0}|{1}|{2}|{3}|{4}' -f $record.fixture_geometry,$record.rows,$record.dimension,$record.bits,$record.workers
    if(!$allocationCells.ContainsKey($cell)){$allocationCells[$cell]=[ordered]@{baseline=[System.Collections.Generic.List[object]]::new();direct=[System.Collections.Generic.List[object]]::new()}}
    if($record.treatment -eq 'ENC-BASELINE'){$allocationCells[$cell].baseline.Add($record.allocation)}elseif($record.treatment -eq 'ENC-DIRECT'){$allocationCells[$cell].direct.Add($record.allocation)}
}
$requestedReductions=[System.Collections.Generic.List[double]]::new();$peakReductions=[System.Collections.Generic.List[double]]::new();$allocationCellDetails=[System.Collections.Generic.List[object]]::new();$retainedChanged=$false;$allocationReducedCells=0
foreach($cell in $allocationCells.Keys){
    $base=$allocationCells[$cell].baseline;$direct=$allocationCells[$cell].direct
    if($base.Count -ne 3 -or $direct.Count -ne 3){throw "Allocation cell lacks three paired repetitions: $cell"}
    $baseRequested=Get-Median ([double[]]@($base|ForEach-Object{[double]$_.requested_bytes}));$directRequested=Get-Median ([double[]]@($direct|ForEach-Object{[double]$_.requested_bytes}))
    $basePeak=Get-Median ([double[]]@($base|ForEach-Object{[double]$_.peak_increment}));$directPeak=Get-Median ([double[]]@($direct|ForEach-Object{[double]$_.peak_increment}))
    $baseRetained=Get-Median ([double[]]@($base|ForEach-Object{[double]$_.retained_delta}));$directRetained=Get-Median ([double[]]@($direct|ForEach-Object{[double]$_.retained_delta}))
    if($baseRequested -le 0 -or $basePeak -le 0){throw "Invalid allocation denominator: $cell"}
    $requestedReductions.Add(100.0*(1.0-$directRequested/$baseRequested));$peakReductions.Add(100.0*(1.0-$directPeak/$basePeak))
    if($directRequested -lt $baseRequested){$allocationReducedCells++};if($directRetained -ne $baseRetained){$retainedChanged=$true}
    $parts=$cell.Split('|')
    $allocationCellDetails.Add([ordered]@{geometry=$parts[0];rows=[int]$parts[1];dimension=[int]$parts[2];bits=[int]$parts[3];workers=[int]$parts[4];baseline_median_requested_bytes=$baseRequested;direct_median_requested_bytes=$directRequested;requested_reduction_percent=[Math]::Round(100.0*(1.0-$directRequested/$baseRequested),4);baseline_median_peak_increment=$basePeak;direct_median_peak_increment=$directPeak;peak_increment_reduction_percent=[Math]::Round(100.0*(1.0-$directPeak/$basePeak),4);baseline_median_retained_delta=$baseRetained;direct_median_retained_delta=$directRetained})
}
$verificationStatus = [string]$verification.status
$verificationFailures = @($verification.failures)
$expectedCorrectness = [ordered]@{fixture_comparisons=336;numeric_boundary_checks=48;invalid_input_cases=6}
$observedCorrectness = [ordered]@{fixture_comparisons=[int]$verification.fixture_comparisons;numeric_boundary_checks=@($verification.boundary_checks).Count;invalid_input_cases=@($verification.invalid_cases).Count}
$correctnessCountsMatch = ($observedCorrectness.fixture_comparisons -eq $expectedCorrectness.fixture_comparisons -and $observedCorrectness.numeric_boundary_checks -eq $expectedCorrectness.numeric_boundary_checks -and $observedCorrectness.invalid_input_cases -eq $expectedCorrectness.invalid_input_cases)
$testIds=@('test-candidate-contracts-v04','test-candidate-allocations-v04','test-reference-contracts-v04','test-reference-allocations-v04','test-harness-v04')
$testCommands=@($commandResults|Where-Object{$testIds -contains $_.command_id})
$testFailures=@($testCommands|Where-Object{$_.status -cne 'PASS'})
$allComplete=($inputStatus -eq 'PASS' -and $commandResults.Count -eq $requiredCommandIds.Count -and $failedCommands.Count -eq 0 -and $testFailures.Count -eq 0 -and $timingCoverage.status -eq 'PASS' -and $allocationCoverage.status -eq 'PASS' -and $lifecycleCoverage.status -eq 'PASS' -and $timingParity.status -eq 'PASS' -and $allocationParity.status -eq 'PASS' -and $lifecycleParity.status -eq 'PASS' -and $verificationStatus -eq 'PASS' -and $verificationFailures.Count -eq 0 -and $correctnessCountsMatch -and $phases.Count -eq 20 -and $memory.Count -eq 8)
$freezeBinaries=@($freezeBReceipt.executables|ForEach-Object{[ordered]@{name=$_.name;path=$_.path;bytes=$_.bytes;sha256=$_.sha256;observed_sha256=(Get-Sha256 ([string]$_.path));matches=((Get-Sha256 ([string]$_.path)) -ceq [string]$_.sha256)}})
if(@($freezeBinaries|Where-Object{-not $_.matches}).Count -ne 0){$allComplete=$false}
$lifecycleArtifactFiles=[System.Collections.Generic.List[object]]::new()
foreach($bits in @(2,4)){
    foreach($treatment in @('baseline','direct')){
        $relative="evidence/artifacts/4096-isotropic-d768-$($bits)bit-enc-$treatment.phxq1"
        $path=Join-Path $root $relative.Replace('/',[IO.Path]::DirectorySeparatorChar)
        if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw "Lifecycle artifact is missing: $relative"}
        $item=Get-Item -LiteralPath $path
        $lifecycleArtifactFiles.Add([ordered]@{path=$relative;bytes=[int64]$item.Length;sha256=(Get-Sha256 $path)})
    }
}
$lifecycleArtifactParity=[System.Collections.Generic.List[object]]::new()
foreach($bits in @(2,4)){
    $base=$lifecycleArtifactFiles|Where-Object{$_.path -like "*-$($bits)bit-enc-baseline.phxq1"}|Select-Object -First 1
    $direct=$lifecycleArtifactFiles|Where-Object{$_.path -like "*-$($bits)bit-enc-direct.phxq1"}|Select-Object -First 1
    $lifecycleArtifactParity.Add([ordered]@{bits=$bits;byte_count_equal=($base.bytes -eq $direct.bytes);sha256_equal=($base.sha256 -ceq $direct.sha256);status=if($base.bytes -eq $direct.bytes -and $base.sha256 -ceq $direct.sha256){'PASS'}else{'FAIL'}})
}
if(@($lifecycleArtifactParity|Where-Object{$_.status -ne 'PASS'}).Count -ne 0){$allComplete=$false}
$rawArtifactPaths=@('evidence/raw/timing-v04.jsonl','evidence/raw/allocations-v04.jsonl','evidence/raw/lifecycle-v04.jsonl','evidence/raw/phases-v04.jsonl','evidence/raw/memory-v04.json','evidence/receipts/verification-v04.json')
$rawArtifactHashes=@($rawArtifactPaths|ForEach-Object{$path=Join-Path $root $_;$item=Get-Item -LiteralPath $path;[ordered]@{path=$_;bytes=[int64]$item.Length;sha256=(Get-Sha256 $path)}})
$result=[ordered]@{
    schema='tq-eq1-execution-finalizer/v4';identity='tq-r01-eq1-finalizer-v04';status=if($allComplete){'ENGINEERING_RUN_COMPLETE'}else{'ENGINEERING_RUN_INCOMPLETE_OR_FAILED'}
    evidence_status='DEVELOPMENTAL_PROPOSED';scientific_promotion=$false;production_authority='none';integration_authority='none'
    frozen_parents=[ordered]@{
        owner_directive_sha256=$manifest.authority_directive_sha256;freeze_a_manifest_sha256=$freezeAHash;freeze_a_receipt_sha256=(Get-Sha256 $FreezeReceiptPath)
        source_manifest_sha256=(Get-Sha256 $sourceManifestPath);treatment_manifest_sha256=$manifest.parent_bindings.treatment_manifest_sha256
        domain_manifest_sha256=(Get-Sha256 (Join-Path $evidence 'domain-manifest-v04.json'));fixture_manifest_sha256=(Get-Sha256 (Join-Path $evidence 'fixtures-v04.json'))
        dependency_reconciliation_sha256=$manifest.parent_bindings.dependency_reconciliation_sha256;toolchain_manifest_sha256=$manifest.parent_bindings.toolchain_manifest_sha256
        premeasurement_bindings_sha256=$manifest.parent_bindings.premeasurement_bindings_sha256
        freeze_b_manifest_sha256=$freezeBHash;freeze_b_receipt_sha256=(Get-Sha256 $freezeBReceiptPath)
        incumbent_tree_sha256=([string]($sourceManifest.code_trees|Where-Object{$_.root -eq 'reference/compiled-incumbent'}|Select-Object -First 1).sha256)
        candidate_tree_sha256=([string]($sourceManifest.code_trees|Where-Object{$_.root -eq 'candidate/phoenix-turboquant-candidate'}|Select-Object -First 1).sha256)
        harness_tree_sha256=([string]($sourceManifest.code_trees|Where-Object{$_.root -eq 'harness'}|Select-Object -First 1).sha256)
        active_local_dependency_tree_sha256=$sourceManifest.current_inputs.active_local_dependency_tree_sha256
    }
    source_reconciliation=[ordered]@{status=$inputStatus;inventory=$inventory;bound_file_count=$manifest.file_count}
    execution_commands=[ordered]@{expected=$manifest.execution.commands.Count;passed=($commandResults|Where-Object{$_.status -eq 'PASS'}).Count;failed=$failedCommands.Count;records=@($commandResults.ToArray())}
    binaries=$freezeBinaries
    correctness=[ordered]@{receipt='evidence/receipts/verification-v04.json';status=$verificationStatus;expected=$expectedCorrectness;observed=$observedCorrectness;counts_match=$correctnessCountsMatch;failures=$verificationFailures.Count}
    coverage=[ordered]@{timing=$timingCoverage;allocation=$allocationCoverage;lifecycle=$lifecycleCoverage;phase_diagnostic_records=$phases.Count;process_memory_observations=$memory.Count;fixture_geometries=@($domain.correctness.geometries).Count}
    output_parity=[ordered]@{timing=$timingParity;allocation=$allocationParity;lifecycle_records=$lifecycleParity;lifecycle_artifact_files=@($lifecycleArtifactParity.ToArray());raw_artifacts=$rawArtifactHashes}
    performance_summary=[ordered]@{
        timing_cells=$timingPairs.Count;median_of_cell_median_direct_to_baseline_ratio=[Math]::Round((Get-Median ([double[]]$cellLatencyRatios.ToArray())),8);median_cell_latency_change_percent=[Math]::Round(100.0*((Get-Median ([double[]]$cellLatencyRatios.ToArray()))-1.0),4);cells_slower=$cellsSlower;cells_faster=$cellsFaster
        aggregate_baseline_seconds=[Math]::Round($aggregateBaseline/1e9,6);aggregate_direct_seconds=[Math]::Round($aggregateDirect/1e9,6);aggregate_latency_change_percent=if($aggregateBaseline -gt 0){[Math]::Round(100.0*($aggregateDirect/$aggregateBaseline-1.0),4)}else{$null}
        allocation_cells=$allocationCells.Count;median_requested_allocation_reduction_percent=[Math]::Round((Get-Median ([double[]]$requestedReductions.ToArray())),4);median_peak_increment_reduction_percent=[Math]::Round((Get-Median ([double[]]$peakReductions.ToArray())),4);cells_with_requested_allocation_reduction=$allocationReducedCells;retained_output_allocation_changed=$retainedChanged
        process_memory_conclusion='Coarse sampled observations only; no general RSS or private-bytes reduction claim.';timing_cell_details=@($timingCellDetails.ToArray());allocation_cell_details=@($allocationCellDetails.ToArray())
    }
    debug_test_scope='V04 uses the frozen release test commands; inherited intermittent V03 debug allocation stack-overflow behavior was not retested here.'
    disposition=if($allComplete){'Fresh V04 measurements are internally complete under Freeze A and Freeze B. They remain developmental proposed evidence, AI-only, metadata-only, and confer no integration or production authority.'}else{'Preserve this incomplete V04 attempt and its receipts. Do not pool V03 observations or claim a completed independent reproduction.'}
    finalized_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
}
Write-NewJson ([IO.Path]::GetFullPath($OutputPath)) $result
Write-Output (ConvertTo-Json -InputObject ([ordered]@{status=$result.status;timing=$timing.Count;allocation=$allocation.Count;lifecycle=$lifecycle.Count;phase=$phases.Count;memory=$memory.Count;output=$OutputPath}) -Compress)
if (!$allComplete) { exit 125 }
