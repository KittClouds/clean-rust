param()

$ErrorActionPreference = 'Stop'
$campaignRoot = Split-Path -Parent $PSScriptRoot
$repoRoot = Join-Path $campaignRoot 'references\continuous-memory-machines'
$artifactRoot = Join-Path $campaignRoot 'artifacts\stage-a\associative-recall-cpu-v02'
$python = 'D:\cmm-01-developing-organism-v01\envs\cmm-cpu\Scripts\python.exe'
$specPath = Join-Path $artifactRoot 'run-spec.json'
$recordPath = Join-Path $artifactRoot 'run-records.jsonl'
$attemptCpuBudgetSeconds = 10.75 * 3600.0
$campaignRamLimit = 0.75
$completedTreeCpuSeconds = 0.0

function Add-ProcessTreeHandles([int]$rootPid, [hashtable]$handleMap) {
    $processRows = @(Get-CimInstance Win32_Process)
    $pending = [Collections.Generic.Queue[int]]::new()
    $seen = [Collections.Generic.HashSet[int]]::new()
    $null = $seen.Add($rootPid)
    $pending.Enqueue($rootPid)
    while ($pending.Count -gt 0) {
        $parentId = $pending.Dequeue()
        foreach ($row in $processRows) {
            if ([int]$row.ParentProcessId -eq $parentId) {
                $childId = [int]$row.ProcessId
                if ($seen.Add($childId)) { $pending.Enqueue($childId) }
            }
        }
    }
    foreach ($processId in $seen) {
        if (-not $handleMap.ContainsKey([string]$processId)) {
            try { $handleMap[[string]$processId] = [Diagnostics.Process]::GetProcessById($processId) } catch { }
        }
    }
}

function Get-TreeCpuSeconds([hashtable]$handleMap) {
    $sum = 0.0
    foreach ($handle in $handleMap.Values) {
        try { $sum += $handle.TotalProcessorTime.TotalSeconds } catch { }
    }
    return $sum
}

if (-not (Test-Path -LiteralPath $python)) { throw "Pinned CMM CPU environment not found: $python" }
if (-not (Test-Path -LiteralPath (Join-Path $repoRoot 'main.py'))) { throw "Pinned source checkout not found: $repoRoot" }
New-Item -ItemType Directory -Force -Path $artifactRoot | Out-Null
$specHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $specPath).Hash

$env:OMP_NUM_THREADS = '4'
$env:MKL_NUM_THREADS = '4'
$env:OPENBLAS_NUM_THREADS = '4'
$env:CUDA_VISIBLE_DEVICES = ''
$env:PYTHONUNBUFFERED = '1'

$models = @(
    @{ Name = 'CMM'; Options = @('model.num_long_term_memory_tokens=32') },
    @{ Name = 'CTM'; Options = @() }
)

foreach ($model in $models) {
    foreach ($seed in @(0, 1, 2)) {
        $runName = "$($model.Name)-seed-$seed"
        $runDir = Join-Path $artifactRoot $runName
        New-Item -ItemType Directory -Force -Path $runDir | Out-Null
        $env:CMM_RUN_DIR = $runDir
        $stdoutPath = Join-Path $runDir 'stdout.log'
        $stderrPath = Join-Path $runDir 'stderr.log'
        $cliArgs = @(
            'main.py',
            "model=$($model.Name)",
            'task=AssociativeRecall',
            "seed=$seed",
            'device=-1',
            'model.d_model=64',
            'model.memory_length=10',
            'training.epochs=80',
            'training.batch_size=32',
            'training.learning_rate=1e-4',
            'training.compile=false',
            'training.num_workers=0',
            'evaluation.evaluation_interval=20',
            'task.num_samples=1600',
            'logging.wandb.enabled=false',
            'checkpoint.enabled=false',
            'hydra.run.dir=${oc.env:CMM_RUN_DIR}'
        ) + $model.Options

        $startedUtc = [DateTime]::UtcNow.ToString('o')
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $launcher = Start-Process -FilePath $python -ArgumentList $cliArgs -WorkingDirectory $repoRoot -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
        $handles = @{}
        $handles[[string]$launcher.Id] = [Diagnostics.Process]::GetProcessById($launcher.Id)
        Write-Output "START $runName pid=$($launcher.Id) spec_sha256=$specHash output=$runDir"

        $guardStop = $false
        $ticks = 0
        $maxObservedTreeCpuSeconds = 0.0
        while ($true) {
            Start-Sleep -Seconds 5
            $launcher.Refresh()
            Add-ProcessTreeHandles -rootPid $launcher.Id -handleMap $handles
            $treeCpuSeconds = Get-TreeCpuSeconds -handleMap $handles
            if ($treeCpuSeconds -gt $maxObservedTreeCpuSeconds) { $maxObservedTreeCpuSeconds = $treeCpuSeconds }
            $os = Get-CimInstance Win32_OperatingSystem
            $usedFraction = 1.0 - ($os.FreePhysicalMemory / $os.TotalVisibleMemorySize)
            $ticks += 1

            if (($ticks % 6) -eq 0 -or $launcher.HasExited) {
                Write-Output ("RUN {0} elapsed={1:n0}s process_tree_cpu={2:n0}s host_ram_used={3:p1}" -f $runName, $timer.Elapsed.TotalSeconds, $treeCpuSeconds, $usedFraction)
            }

            if ($usedFraction -ge $campaignRamLimit -or ($completedTreeCpuSeconds + $treeCpuSeconds) -ge $attemptCpuBudgetSeconds) {
                & taskkill.exe /PID $launcher.Id /T /F | Out-Null
                $guardStop = $true
                break
            }
            if ($launcher.HasExited) { break }
        }

        $launcher.Refresh()
        $timer.Stop()
        $treeCpuSeconds = Get-TreeCpuSeconds -handleMap $handles
        if ($treeCpuSeconds -gt $maxObservedTreeCpuSeconds) { $maxObservedTreeCpuSeconds = $treeCpuSeconds }
        $treeCpuSeconds = $maxObservedTreeCpuSeconds
        $completedTreeCpuSeconds += $maxObservedTreeCpuSeconds
        $exitCode = if ($guardStop) { -1 } elseif ($launcher.HasExited) { $launcher.ExitCode } else { -1 }
        $summaryPath = Join-Path $runDir 'summary.json'
        $summary = $null
        if (Test-Path -LiteralPath $summaryPath) {
            try { $summary = Get-Content -Raw -LiteralPath $summaryPath | ConvertFrom-Json } catch { $summary = $null }
        }

        $record = [ordered]@{
            run = $runName
            model = $model.Name
            seed = $seed
            status = if ($guardStop) { 'STOPPED_RESOURCE_GUARD' } elseif ($exitCode -eq 0 -and $null -ne $summary) { 'COMPLETED' } else { 'FAILED_OR_INCOMPLETE' }
            started_utc = $startedUtc
            finished_utc = [DateTime]::UtcNow.ToString('o')
            wall_seconds = [math]::Round($timer.Elapsed.TotalSeconds, 3)
            process_tree_cpu_seconds = [math]::Round($treeCpuSeconds, 3)
            cumulative_campaign_attempt_cpu_seconds = [math]::Round($completedTreeCpuSeconds, 3)
            exit_code = $exitCode
            summary = $summary
            run_spec_sha256 = $specHash
            stdout = $stdoutPath
            stderr = $stderrPath
            resource_guard_stopped = $guardStop
        }
        ($record | ConvertTo-Json -Depth 8 -Compress) | Add-Content -LiteralPath $recordPath -Encoding utf8
        Write-Output ("DONE {0} status={1} wall={2:n0}s tree_cpu={3:n0}s exit={4}" -f $runName, $record.status, $timer.Elapsed.TotalSeconds, $treeCpuSeconds, $exitCode)

        foreach ($handle in $handles.Values) { try { $handle.Dispose() } catch { } }
        if ($guardStop) { throw "Stopped $runName at the authorized resource ceiling; logs and run records are retained." }
        if ($exitCode -ne 0 -or $null -eq $summary) { throw "Run $runName failed or did not produce summary.json; logs and run records are retained." }
    }
}

$aggregate = [ordered]@{
    attempt_id = 'A3-assoc-recall-cmm-vs-ctm-cpu-screen-20261212-01'
    status = 'ALL_SIX_RUNS_COMPLETED'
    run_spec_sha256 = $specHash
    runs = Get-Content -LiteralPath $recordPath | ForEach-Object { $_ | ConvertFrom-Json }
    cumulative_process_tree_cpu_seconds = [math]::Round($completedTreeCpuSeconds, 3)
    cumulative_process_tree_cpu_hours = [math]::Round($completedTreeCpuSeconds / 3600.0, 5)
    completed_utc = [DateTime]::UtcNow.ToString('o')
}
$aggregate | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $artifactRoot 'aggregate-summary.json') -Encoding utf8
Write-Output ("ALL RUNS COMPLETE cumulative_cpu_hours={0:n3}" -f ($completedTreeCpuSeconds / 3600.0))
