param(
    [Parameter(Mandatory = $true)][string]$SourcePath,
    [Parameter(Mandatory = $true)][string]$ModelRoot,
    [Parameter(Mandatory = $true)][string]$OrtDll,
    [Parameter(Mandatory = $true)][string]$B08Receipt,
    [Parameter(Mandatory = $true)][string]$RunnerExe,
    [Parameter(Mandatory = $true)][string]$ExperimentRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-NewJson([string]$Path, $Value) {
    $json = $Value | ConvertTo-Json -Depth 12
    $encoding = New-Object System.Text.UTF8Encoding($false)
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
        $bytes = $encoding.GetBytes($json + "`n")
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    }
    finally { $stream.Dispose() }
}

function Quote-WindowsArgument([string]$Value) {
    return '"' + $Value.Replace('"', '\"') + '"'
}

function Get-FreePhysicalBytes {
    $os = Get-CimInstance Win32_OperatingSystem
    return [long]$os.FreePhysicalMemory * 1024
}

function Get-TextSha256([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    }
    finally { $sha.Dispose() }
}

$sourceName = [System.IO.Path]::GetFileName($SourcePath)
$expectedSourceSha256 = '1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df'
$source = Get-Item -LiteralPath $SourcePath
$model = Get-Item -LiteralPath $ModelRoot
$ort = Get-Item -LiteralPath $OrtDll
$b08 = Get-Item -LiteralPath $B08Receipt
$runner = Get-Item -LiteralPath $RunnerExe
if ($source.PSIsContainer -or -not $model.PSIsContainer -or $ort.PSIsContainer -or $b08.PSIsContainer -or $runner.PSIsContainer) {
    throw 'A required source, model, runtime, baseline receipt, or runner path has the wrong file/directory type.'
}

$receiptDir = Join-Path $ExperimentRoot 'receipts'
$null = New-Item -ItemType Directory -Path $receiptDir -Force
$startPath = Join-Path $receiptDir 'forge-enoch-pool-shape-cbr-r1-start.json'
$resultPath = Join-Path $receiptDir 'forge-enoch-pool-shape-cbr-r1-result.json'
if ((Test-Path -LiteralPath $startPath) -or (Test-Path -LiteralPath $resultPath)) {
    throw 'Refusing to overwrite a prior C-B-R experiment manifest or result.'
}

$computer = Get-CimInstance Win32_ComputerSystem
$processor = Get-CimInstance Win32_Processor | Select-Object -First 1
$os = Get-CimInstance Win32_OperatingSystem
$power = (powercfg /getactivescheme | Out-String).Trim()
$machine = [ordered]@{
    observed_local = [DateTimeOffset]::Now.ToString('o')
    cpu_name = $processor.Name.Trim()
    physical_cores = [int]$processor.NumberOfCores
    logical_processors = [int]$processor.NumberOfLogicalProcessors
    runtime_logical_processors = [int][Environment]::ProcessorCount
    total_memory_bytes = [long]$computer.TotalPhysicalMemory
    free_memory_at_start_bytes = (Get-FreePhysicalBytes)
    os_caption = $os.Caption
    os_build = $os.BuildNumber
    active_power_scheme = $power
    process_priority = 'Normal'
    gpu_used = $false
}

$runnerSha256 = (Get-FileHash -LiteralPath $RunnerExe -Algorithm SHA256).Hash.ToLowerInvariant()
$schedule = @(
    [pscustomobject]@{ pair = 1; role = 'control'; workers = 2; threads = 4; run = 'C1' },
    [pscustomobject]@{ pair = 1; role = 'candidate'; workers = 4; threads = 2; run = 'R1' },
    [pscustomobject]@{ pair = 2; role = 'candidate'; workers = 4; threads = 2; run = 'R2' },
    [pscustomobject]@{ pair = 2; role = 'control'; workers = 2; threads = 4; run = 'C2' },
    [pscustomobject]@{ pair = 3; role = 'control'; workers = 2; threads = 4; run = 'C3' },
    [pscustomobject]@{ pair = 3; role = 'candidate'; workers = 4; threads = 2; run = 'R3' }
)

$runFiles = @{}
foreach ($step in $schedule) {
    $receiptName = 'forge-enoch-integration-pool-{0}-p{1}-{2}x{3}-r1.json' -f $step.role, $step.pair, $step.workers, $step.threads
    $receiptPath = Join-Path $receiptDir $receiptName
    $sampleName = 'forge-enoch-pool-shape-{0}-r1.json' -f $step.run.ToLowerInvariant()
    $samplePath = Join-Path $receiptDir $sampleName
    if ((Test-Path -LiteralPath $receiptPath) -or (Test-Path -LiteralPath $samplePath)) {
        throw "Refusing to overwrite prior run artifacts for $($step.run)."
    }
    $runFiles[$step.run] = [ordered]@{ receipt = $receiptPath; sample = $samplePath }
}

$start = [ordered]@{
    schema = 'phoenix_forge_enoch_pool_shape_cbr_start_v01'
    benchmark_id = 'PHOENIX_FORGE_ENOCH_POOL_SHAPE_CBR_R1'
    status = 'STARTED'
    claim_scope = 'Complete Enoch full integration runner; worker/thread geometry only; same eight total intra-op threads; exact frozen B08 output required'
    source = [ordered]@{ basename = $sourceName; bytes = 329220; sha256 = $expectedSourceSha256; parsed_data_persisted = $false }
    model = [ordered]@{ provider = 'CPUExecutionProvider'; precision = 'FP32'; revision = 'fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0' }
    runner = [ordered]@{ path = $RunnerExe; sha256 = $runnerSha256 }
    machine = $machine
    protocol = [ordered]@{
        variable_changed = 'worker_count and threads_per_worker, with their product fixed at 8'
        control = '2 workers x 4 threads'
        candidate = '4 workers x 2 threads'
        schedule = @($schedule)
        correctness_gate = 'PASS_INTEGRATED_EVIDENCE_ONLY, all 26 regions, 4427 mentions, exact B08 fingerprint, zero invalid spans/labels/scores'
        performance_gate = 'candidate inference and end-to-end medians each at least 3 percent faster, and candidate wins all three adjacent paired comparisons'
        resource_abort_floor_free_memory_bytes = 2147483648
        no_warmup = 'Each trial is a fresh process; the production-like cold process startup is included in end-to-end timing; model startup and NER stage are also reported separately.'
        retention = 'source and parsed products remain transient; receipts contain only metadata'
    }
}
Write-NewJson $startPath $start

$trialResults = [System.Collections.Generic.List[object]]::new()
$batchFailure = $null
foreach ($step in $schedule) {
    $file = $runFiles[$step.run]
    $freeAtLaunch = Get-FreePhysicalBytes
    if ($freeAtLaunch -lt 6442450944) {
        $batchFailure = 'Insufficient free memory for another model-pool trial.'
        $blocked = [ordered]@{
            schema = 'phoenix_forge_enoch_pool_shape_trial_v01'
            run = $step.run; pair = $step.pair; role = $step.role
            workers = $step.workers; threads_per_worker = $step.threads
            status = 'NOT_STARTED_MEMORY_GUARD'
            free_memory_at_decision_bytes = $freeAtLaunch
        }
        Write-NewJson $file.sample $blocked
        $trialResults.Add($blocked)
        break
    }

    $argv = @($SourcePath, $ModelRoot, $OrtDll, $B08Receipt, $file.receipt, [string]$step.workers, [string]$step.threads)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $RunnerExe
    $psi.Arguments = (($argv | ForEach-Object { Quote-WindowsArgument ([string]$_) }) -join ' ')
    $psi.WorkingDirectory = $ExperimentRoot
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['ORT_DYLIB_PATH'] = $OrtDll
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    $clock = [Diagnostics.Stopwatch]::StartNew()
    if (-not $process.Start()) { throw "Could not start runner for $($step.run)." }
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $peakWorkingSet = [long]0
    $peakPrivateBytes = [long]0
    $minFreeBytes = $freeAtLaunch
    $memorySamples = 0
    $cpuSamples = [System.Collections.Generic.List[double]]::new()
    $memoryAborted = $false
    while (-not $process.WaitForExit(2000)) {
        $process.Refresh()
        $peakWorkingSet = [Math]::Max($peakWorkingSet, [long]$process.WorkingSet64)
        $peakPrivateBytes = [Math]::Max($peakPrivateBytes, [long]$process.PrivateMemorySize64)
        $memorySamples++
        if (($memorySamples % 3) -eq 0) {
            $freeNow = Get-FreePhysicalBytes
            $minFreeBytes = [Math]::Min($minFreeBytes, $freeNow)
            if ($freeNow -lt 2147483648) {
                $memoryAborted = $true
                $process.Kill()
                break
            }
        }
        if (($memorySamples % 5) -eq 0) {
            $procCpu = $process.TotalProcessorTime.TotalSeconds
            $elapsedSeconds = [Math]::Max(0.001, $clock.Elapsed.TotalSeconds)
            $cpuSamples.Add([Math]::Min(100.0, 100.0 * $procCpu / ($elapsedSeconds * [Environment]::ProcessorCount)))
        }
    }
    $process.WaitForExit()
    $clock.Stop()
    $process.Refresh()
    $peakWorkingSet = [Math]::Max($peakWorkingSet, [long]$process.WorkingSet64)
    $peakPrivateBytes = [Math]::Max($peakPrivateBytes, [long]$process.PrivateMemorySize64)
    $freeAtExit = Get-FreePhysicalBytes
    $minFreeBytes = [Math]::Min($minFreeBytes, $freeAtExit)
    $stdoutText = $stdoutTask.GetAwaiter().GetResult()
    $stderrText = $stderrTask.GetAwaiter().GetResult()
    $engineReceipt = $null
    $engineReceiptSha = $null
    if (Test-Path -LiteralPath $file.receipt) {
        $engineReceiptSha = (Get-FileHash -LiteralPath $file.receipt -Algorithm SHA256).Hash.ToLowerInvariant()
        $engineReceipt = Get-Content -LiteralPath $file.receipt -Raw | ConvertFrom-Json
    }
    $trialStatus = if ($memoryAborted) { 'ABORTED_MEMORY_GUARD' } elseif ($process.ExitCode -eq 0 -and $engineReceipt -and $engineReceipt.status -eq 'PASS_INTEGRATED_EVIDENCE_ONLY') { 'PASS' } else { 'FAIL' }
    $trial = [ordered]@{
        schema = 'phoenix_forge_enoch_pool_shape_trial_v01'
        run = $step.run; pair = $step.pair; role = $step.role
        workers = $step.workers; threads_per_worker = $step.threads; total_intra_threads = $step.workers * $step.threads
        status = $trialStatus; process_exit_code = $process.ExitCode
        elapsed_wall_micros = [long]($clock.Elapsed.TotalMilliseconds * 1000)
        peak_working_set_bytes = $peakWorkingSet; peak_private_bytes = $peakPrivateBytes
        free_memory_at_launch_bytes = $freeAtLaunch; free_memory_min_bytes = $minFreeBytes; free_memory_at_exit_bytes = $freeAtExit
        process_cpu_utilization_sample_mean_percent = if ($cpuSamples.Count) { [Math]::Round(($cpuSamples | Measure-Object -Average).Average, 2) } else { $null }
        resource_samples = $memorySamples
        runner_receipt_path = $file.receipt; runner_receipt_sha256 = $engineReceiptSha
        runner_receipt_status = if ($engineReceipt) { $engineReceipt.status } else { $null }
        ner_micros = if ($engineReceipt) { [long]$engineReceipt.protocol.ner.inference_micros } else { $null }
        end_to_end_micros = if ($engineReceipt) { [long]$engineReceipt.protocol.end_to_end_micros } else { $null }
        ner_fingerprint_blake3 = if ($engineReceipt) { $engineReceipt.protocol.ner.fingerprint_blake3 } else { $null }
        mentions = if ($engineReceipt) { [int]$engineReceipt.protocol.ner.mentions } else { $null }
        completed_regions = if ($engineReceipt) { [int]$engineReceipt.protocol.ner.completed_regions } else { $null }
        invalid_spans = if ($engineReceipt) { [int]$engineReceipt.protocol.ner.invalid_spans } else { $null }
        invalid_labels = if ($engineReceipt) { [int]$engineReceipt.protocol.ner.invalid_labels } else { $null }
        non_finite_scores = if ($engineReceipt) { [int]$engineReceipt.protocol.ner.non_finite_scores } else { $null }
        stderr_sha256 = if ($stderrText.Length) { Get-TextSha256 $stderrText } else { $null }
        stdout_persisted = $false; stderr_persisted = $false; parsed_data_persisted = $false; source_text_persisted = $false
    }
    Write-NewJson $file.sample $trial
    $trialResults.Add($trial)
    Write-Output ('{0}: {1}, NER={2} ms, E2E={3} ms, peak WS={4:N0} MiB, free min={5:N0} MiB' -f $step.run, $trialStatus, ($trial.ner_micros / 1000), ($trial.end_to_end_micros / 1000), ($peakWorkingSet / 1MB), ($minFreeBytes / 1MB))
    if ($trialStatus -ne 'PASS' -or $trial.ner_fingerprint_blake3 -ne 'e243fc22d87dcc5bd3be9b13e6556b5d938db4dd29bd9329379a267b1be91e1e' -or $trial.mentions -ne 4427 -or $trial.completed_regions -ne 26 -or $trial.invalid_spans -ne 0 -or $trial.invalid_labels -ne 0 -or $trial.non_finite_scores -ne 0) {
        $batchFailure = "Correctness or process gate failed on $($step.run)."
        break
    }
}

$controls = @($trialResults | Where-Object { $_.role -eq 'control' -and $_.status -eq 'PASS' })
$candidates = @($trialResults | Where-Object { $_.role -eq 'candidate' -and $_.status -eq 'PASS' })
$pairs = @()
foreach ($pairId in 1..3) {
    $c = $controls | Where-Object pair -eq $pairId | Select-Object -First 1
    $r = $candidates | Where-Object pair -eq $pairId | Select-Object -First 1
    if ($c -and $r) {
        $pairs += [ordered]@{ pair = $pairId; control_ner_micros = $c.ner_micros; candidate_ner_micros = $r.ner_micros; control_e2e_micros = $c.end_to_end_micros; candidate_e2e_micros = $r.end_to_end_micros; candidate_ner_won = ($r.ner_micros -lt $c.ner_micros); candidate_e2e_won = ($r.end_to_end_micros -lt $c.end_to_end_micros) }
    }
}
$performancePass = $false
$summary = $null
if ($controls.Count -eq 3 -and $candidates.Count -eq 3 -and $pairs.Count -eq 3) {
    $controlNer = [long](($controls | ForEach-Object ner_micros | Sort-Object)[1])
    $candidateNer = [long](($candidates | ForEach-Object ner_micros | Sort-Object)[1])
    $controlE2e = [long](($controls | ForEach-Object end_to_end_micros | Sort-Object)[1])
    $candidateE2e = [long](($candidates | ForEach-Object end_to_end_micros | Sort-Object)[1])
    $nerSpeedup = $controlNer / [Math]::Max(1, $candidateNer)
    $e2eSpeedup = $controlE2e / [Math]::Max(1, $candidateE2e)
    $allPairsWon = (@($pairs | Where-Object { $_.candidate_ner_won -and $_.candidate_e2e_won }).Count -eq 3)
    $performancePass = $nerSpeedup -ge 1.03 -and $e2eSpeedup -ge 1.03 -and $allPairsWon
    $summary = [ordered]@{ control_median_ner_micros = $controlNer; candidate_median_ner_micros = $candidateNer; candidate_ner_speedup = [Math]::Round($nerSpeedup, 5); control_median_e2e_micros = $controlE2e; candidate_median_e2e_micros = $candidateE2e; candidate_e2e_speedup = [Math]::Round($e2eSpeedup, 5); all_three_pairs_candidate_won_both_metrics = $allPairsWon; minimum_required_speedup = 1.03 }
}
$batchStatus = if ($batchFailure) { 'INCOMPLETE_OR_CORRECTNESS_FAIL' } elseif ($performancePass) { 'PASS_4X2_POOL_SHAPE' } else { 'REJECT_4X2_NO_QUALIFIED_GAIN' }
$result = [ordered]@{
    schema = 'phoenix_forge_enoch_pool_shape_cbr_result_v01'
    benchmark_id = 'PHOENIX_FORGE_ENOCH_POOL_SHAPE_CBR_R1'
    status = $batchStatus
    failure_reason_sha256 = if ($batchFailure) { Get-TextSha256 $batchFailure } else { $null }
    start_receipt_sha256 = (Get-FileHash -LiteralPath $startPath -Algorithm SHA256).Hash.ToLowerInvariant()
    source_sha256 = $expectedSourceSha256
    runner_sha256 = $runnerSha256
    machine = $machine
    trials = @($trialResults)
    paired_comparisons = @($pairs)
    summary = $summary
    correctness_gate_pass = ($trialResults.Count -eq 6 -and @($trialResults | Where-Object { $_.status -ne 'PASS' }).Count -eq 0)
    performance_gate_pass = $performancePass
    source_text_persisted = $false; parsed_data_persisted = $false; mention_surfaces_persisted = $false; model_outputs_persisted = $false
}
Write-NewJson $resultPath $result
Write-Output ('BATCH {0}: {1}' -f $batchStatus, $resultPath)
if ($batchStatus -eq 'INCOMPLETE_OR_CORRECTNESS_FAIL') { exit 2 }
if (-not $performancePass) { exit 3 }
