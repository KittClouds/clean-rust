param()

$ErrorActionPreference = 'Stop'
$campaignRoot = Split-Path -Parent $PSScriptRoot
$repoRoot = Join-Path $campaignRoot 'references\continuous-memory-machines'
$artifactRoot = Join-Path $campaignRoot 'artifacts\stage-a\associative-recall-cpu-v01'
$python = 'D:\cmm-01-developing-organism-v01\envs\cmm-cpu\Scripts\python.exe'
$recordPath = Join-Path $artifactRoot 'run-records.jsonl'
$completedCpuSeconds = 0.0
$cpuBudgetSeconds = 11.75 * 60.0 * 60.0
$ramLimit = 0.75

if (-not (Test-Path -LiteralPath $python)) { throw "Pinned CMM CPU environment not found: $python" }
if (-not (Test-Path -LiteralPath (Join-Path $repoRoot 'main.py'))) { throw "Pinned source checkout not found: $repoRoot" }
New-Item -ItemType Directory -Force -Path $artifactRoot | Out-Null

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
            'training.epochs=200',
            'training.batch_size=32',
            'training.learning_rate=1e-4',
            'training.compile=false',
            'training.num_workers=0',
            'evaluation.evaluation_interval=10',
            'task.num_samples=6400',
            'logging.wandb.enabled=false',
            'checkpoint.enabled=false',
            'hydra.run.dir=${oc.env:CMM_RUN_DIR}'
        ) + $model.Options

        $startedUtc = [DateTime]::UtcNow.ToString('o')
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $process = Start-Process -FilePath $python -ArgumentList $cliArgs -WorkingDirectory $repoRoot -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
        Write-Output "START $runName pid=$($process.Id) output=$runDir"

        $stoppedByGuard = $false
        while (-not $process.HasExited) {
            Start-Sleep -Seconds 30
            $process.Refresh()
            if ($process.HasExited) { break }

            $os = Get-CimInstance Win32_OperatingSystem
            $usedFraction = 1.0 - ($os.FreePhysicalMemory / $os.TotalVisibleMemorySize)
            $cpuSeconds = [double]$process.CPU
            Write-Output ("RUN {0} elapsed={1:n0}s cpu={2:n0}s host_ram_used={3:p1}" -f $runName, $timer.Elapsed.TotalSeconds, $cpuSeconds, $usedFraction)

            if ($usedFraction -ge $ramLimit -or ($completedCpuSeconds + $cpuSeconds) -ge $cpuBudgetSeconds) {
                $process.Kill()
                $process.WaitForExit()
                $stoppedByGuard = $true
                break
            }
        }

        $timer.Stop()
        $process.Refresh()
        $cpuSeconds = [double]$process.CPU
        $completedCpuSeconds += $cpuSeconds
        $exitCode = if ($stoppedByGuard) { -1 } else { $process.ExitCode }
        $summaryPath = Join-Path $runDir 'summary.json'
        $summary = $null
        if (Test-Path -LiteralPath $summaryPath) {
            try { $summary = Get-Content -Raw -LiteralPath $summaryPath | ConvertFrom-Json } catch { $summary = $null }
        }

        $record = [ordered]@{
            run = $runName
            model = $model.Name
            seed = $seed
            status = if ($stoppedByGuard) { 'STOPPED_RESOURCE_GUARD' } elseif ($exitCode -eq 0 -and $null -ne $summary) { 'COMPLETED' } else { 'FAILED_OR_INCOMPLETE' }
            started_utc = $startedUtc
            finished_utc = [DateTime]::UtcNow.ToString('o')
            wall_seconds = [math]::Round($timer.Elapsed.TotalSeconds, 3)
            process_cpu_seconds = [math]::Round($cpuSeconds, 3)
            cumulative_process_cpu_seconds = [math]::Round($completedCpuSeconds, 3)
            exit_code = $exitCode
            summary = $summary
            stdout = $stdoutPath
            stderr = $stderrPath
            resource_guard_stopped = $stoppedByGuard
        }
        ($record | ConvertTo-Json -Depth 8 -Compress) | Add-Content -LiteralPath $recordPath -Encoding utf8
        Write-Output ("DONE {0} status={1} wall={2:n0}s cpu={3:n0}s exit={4}" -f $runName, $record.status, $timer.Elapsed.TotalSeconds, $cpuSeconds, $exitCode)

        if ($stoppedByGuard) { throw "Stopped $runName at the authorized resource ceiling; run records are retained." }
        if ($exitCode -ne 0 -or $null -eq $summary) { throw "Run $runName failed or did not produce summary.json; run records are retained." }
    }
}

$aggregate = [ordered]@{
    attempt_id = 'A2-assoc-recall-cmm-vs-ctm-cpu-20261212-01'
    status = 'ALL_SIX_RUNS_COMPLETED'
    runs = Get-Content -LiteralPath $recordPath | ForEach-Object { $_ | ConvertFrom-Json }
    cumulative_process_cpu_seconds = [math]::Round($completedCpuSeconds, 3)
    cumulative_process_cpu_hours = [math]::Round($completedCpuSeconds / 3600.0, 5)
    completed_utc = [DateTime]::UtcNow.ToString('o')
}
$aggregate | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $artifactRoot 'aggregate-summary.json') -Encoding utf8
Write-Output ("ALL RUNS COMPLETE cumulative_cpu_hours={0:n3}" -f ($completedCpuSeconds / 3600.0))
