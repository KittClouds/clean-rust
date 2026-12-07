[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $CargoArgsJson,
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$')]
    [string] $RunLabel,
    [ValidateRange(1, 5400)]
    [int] $TimeoutSeconds = 1800,
    [string] $WorkspaceRoot = '',
    [string] $TargetRoot = ''
)

$ErrorActionPreference = 'Stop'
$attemptRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$workspace = if ([string]::IsNullOrEmpty($WorkspaceRoot)) { Join-Path $attemptRoot 'workspace' } else { (Resolve-Path -LiteralPath $WorkspaceRoot).Path }
$targetRoot = if ([string]::IsNullOrEmpty($TargetRoot)) { Join-Path $attemptRoot 'target' } else { [IO.Path]::GetFullPath($TargetRoot) }
$tempRoot = Join-Path $attemptRoot 'tmp'
$receiptRoot = Join-Path $attemptRoot 'receipts'
$resourceRoot = Join-Path $receiptRoot 'resource'
$logRoot = Join-Path $resourceRoot 'logs'
$measurementsRoot = Join-Path $attemptRoot 'measurements'
$reportsRoot = Join-Path $attemptRoot 'reports'
$releaseRoot = Join-Path $attemptRoot 'release'
$ledgerPath = Join-Path $resourceRoot 'execution-ledger.jsonl'
$baselinePath = Join-Path $resourceRoot 'resource-baseline-v01.json'
$preflightPath = Join-Path $receiptRoot 'CASTING-PREFLIGHT-V01.json'
$helperPath = Join-Path $PSScriptRoot 'WinJobRunner.cs'
$mutex = [Threading.Mutex]::new($false, 'Local\genesis-foundry-casting-v01-cargo')
$lockHeld = $false
$environmentCaptured = $false
$oldEnvironment = @{}
$CargoArgs = @((ConvertFrom-Json -InputObject $CargoArgsJson) | ForEach-Object { [string]$_ })
if ($CargoArgs.Count -eq 0) { throw 'CargoArgsJson must be a non-empty JSON string array.' }

function Get-TreeBytes([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return [UInt64]0 }
    [UInt64]$sum = 0
    Get-ChildItem -LiteralPath $Path -File -Recurse -Force | ForEach-Object { $sum += [UInt64]$_.Length }
    return $sum
}

function Write-Ledger([object] $Record) {
    $json = ConvertTo-Json -InputObject $Record -Compress -Depth 12
    $bytes = ([Text.UTF8Encoding]::new($false)).GetBytes($json + "`n")
    $stream = [IO.FileStream]::new($ledgerPath, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
}

try {
    if (-not $mutex.WaitOne(0)) { throw 'Another Slipstream supervised build is active.' }
    $lockHeld = $true
    if ($CargoArgs -notcontains '--locked' -or $CargoArgs -notcontains '--offline') {
        throw 'Every supervised Cargo invocation must include --locked and --offline.'
    }
    foreach ($path in @($baselinePath, $preflightPath, $helperPath)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required resource-control file is missing: $path" }
    }
    $baseline = Get-Content -LiteralPath $baselinePath -Raw | ConvertFrom-Json
    $preflight = Get-Content -LiteralPath $preflightPath -Raw | ConvertFrom-Json
    [Int64]$cumulativeBeforeMs = 0
    if (Test-Path -LiteralPath $ledgerPath) {
        foreach ($line in Get-Content -LiteralPath $ledgerPath) {
            if ($line.Trim()) { $entry = $line | ConvertFrom-Json; $cumulativeBeforeMs += [Int64]$entry.elapsed_milliseconds }
        }
    }
    [Int64]$cumulativeCeilingMs = [Int64]$baseline.supervised_execution_ceiling_ms
    $safeRemainingSeconds = [Math]::Floor(($cumulativeCeilingMs - $cumulativeBeforeMs - 5000) / 1000)
    if ($safeRemainingSeconds -lt 1) { throw 'The supervised execution allowance is exhausted.' }
    $TimeoutSeconds = [Math]::Min($TimeoutSeconds, [int]$safeRemainingSeconds)

    $drive = [IO.DriveInfo]::new('C:\')
    [UInt64]$initialFreeBytes = [UInt64]$preflight.initial_c_free_bytes
    [UInt64]$growthBefore = if ($drive.AvailableFreeSpace -lt $initialFreeBytes) {
        $initialFreeBytes - [UInt64]$drive.AvailableFreeSpace
    } else { [UInt64]0 }
    if ($growthBefore -ge [UInt64]$baseline.new_c_growth_ceiling_bytes) { throw 'The approved C: growth ceiling is exhausted.' }
    [UInt64]$diagnosticBefore = (Get-TreeBytes $receiptRoot) + (Get-TreeBytes $measurementsRoot) + (Get-TreeBytes $reportsRoot) + (Get-TreeBytes $releaseRoot)
    if ($diagnosticBefore -ge [UInt64]$baseline.diagnostic_output_ceiling_bytes) { throw 'The diagnostic-output ceiling is exhausted.' }

    $null = New-Item -ItemType Directory -Path $targetRoot -Force
    $null = New-Item -ItemType Directory -Path $tempRoot -Force
    foreach ($name in @('CARGO_TARGET_DIR', 'CARGO_BUILD_JOBS', 'CARGO_INCREMENTAL', 'CARGO_PROFILE_RELEASE_DEBUG', 'TMP', 'TEMP')) {
        $oldEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }
    $environmentCaptured = $true
    [Environment]::SetEnvironmentVariable('CARGO_TARGET_DIR', $targetRoot, 'Process')
    [Environment]::SetEnvironmentVariable('CARGO_BUILD_JOBS', '1', 'Process')
    [Environment]::SetEnvironmentVariable('CARGO_INCREMENTAL', '0', 'Process')
    [Environment]::SetEnvironmentVariable('TMP', $tempRoot, 'Process')
    [Environment]::SetEnvironmentVariable('TEMP', $tempRoot, 'Process')
    $cargo = (Get-Command cargo -ErrorAction Stop).Source
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
    $stdoutPath = Join-Path $logRoot "$stamp-$RunLabel.stdout.log"
    $stderrPath = Join-Path $logRoot "$stamp-$RunLabel.stderr.log"
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $status = 'runner_failed'
    $failure = $null
    $result = $null
    try {
        Add-Type -Path $helperPath -ErrorAction Stop
        $result = [WinJobRunner]::Run(
            $cargo,
            $CargoArgs,
            $workspace,
            $stdoutPath,
            $stderrPath,
            'C:\',
            $initialFreeBytes,
            [UInt64]$baseline.commit_ceiling_bytes,
            [UInt64]$baseline.new_c_growth_ceiling_bytes,
            [UInt64]$baseline.diagnostic_output_ceiling_bytes,
            $TimeoutSeconds
        )
        $status = if ($result.ResourceLimitReached) { 'resource_limit' } elseif ($result.TimedOut) { 'timed_out' } elseif ($result.ExitCode -eq 0) { 'passed' } else { 'failed' }
    } catch { $failure = $_.Exception.Message }
    $watch.Stop()
    [UInt64]$freeAfter = [UInt64]$drive.AvailableFreeSpace
    [UInt64]$growthAfter = if ($freeAfter -lt $initialFreeBytes) { $initialFreeBytes - $freeAfter } else { [UInt64]0 }
    [UInt64]$diagnosticAfter = (Get-TreeBytes $receiptRoot) + (Get-TreeBytes $measurementsRoot) + (Get-TreeBytes $reportsRoot) + (Get-TreeBytes $releaseRoot)
    if (($growthAfter -gt [UInt64]$baseline.new_c_growth_ceiling_bytes) -or
        ($diagnosticAfter -gt [UInt64]$baseline.diagnostic_output_ceiling_bytes)) {
        $status = 'resource_limit'
    }
    $record = [ordered]@{
        schema = 'genesis.foundry.casting.resource-event/v1'
        run_label = $RunLabel
        timestamp_utc = [DateTime]::UtcNow.ToString('o')
        working_directory = $workspace
        command = @('cargo') + @($CargoArgs)
        status = $status
        exit_code = if ($result) { [UInt32]$result.ExitCode } else { $null }
        runner_error = $failure
        elapsed_milliseconds = $watch.ElapsedMilliseconds
        configured_process_group_commit_ceiling_bytes = [UInt64]$baseline.commit_ceiling_bytes
        peak_process_group_commit_bytes = if ($result) { [UInt64]$result.PeakJobCommitBytes } else { $null }
        sampled_peak_process_group_private_bytes = $null
        sampled_peak_process_group_working_set_bytes = $null
        process_memory_sample_count = 0
        process_memory_sampling_status = 'unavailable_in_inherited_WinJobRunner'
        job_limit_readback_matches = if ($result) { [bool]$result.LimitConfigurationReadbackMatches } else { $false }
        new_c_growth_ceiling_bytes = [UInt64]$baseline.new_c_growth_ceiling_bytes
        c_growth_before_bytes = $growthBefore
        peak_c_growth_bytes = if ($result) { [UInt64]$result.PeakDiskGrowthBytes } else { $null }
        c_growth_after_bytes = $growthAfter
        diagnostic_output_ceiling_bytes = [UInt64]$baseline.diagnostic_output_ceiling_bytes
        diagnostic_output_bytes_before = $diagnosticBefore
        diagnostic_output_bytes_after = $diagnosticAfter
        cumulative_execution_ceiling_milliseconds = $cumulativeCeilingMs
        cumulative_execution_before_milliseconds = $cumulativeBeforeMs
        cumulative_execution_after_milliseconds = $cumulativeBeforeMs + $watch.ElapsedMilliseconds
        target_root = $targetRoot
        temp_root = $tempRoot
        stdout_path = $stdoutPath
        stderr_path = $stderrPath
    }
    Write-Ledger $record
    if ($failure) { throw $failure }
    if ($status -in @('resource_limit', 'timed_out')) { exit 5 }
    if ($result.ExitCode -ne 0) { exit [Math]::Min([int]$result.ExitCode, 255) }
} finally {
    if ($environmentCaptured) {
        foreach ($name in $oldEnvironment.Keys) { [Environment]::SetEnvironmentVariable($name, $oldEnvironment[$name], 'Process') }
    }
    if ($lockHeld) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
