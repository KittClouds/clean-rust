[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string[]] $CargoArgs,
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$')]
    [string] $RunLabel,
    [ValidateRange(1, 5400)]
    [int] $TimeoutSeconds = 1800
)

$ErrorActionPreference = 'Stop'
$attemptRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$workspace = Join-Path $attemptRoot 'workspace'
$targetRoot = 'C:\code land\clean-rust\experiments\genesis-refinery-rf04-rf05-v01\test-target-link'
$tempRoot = 'D:\genesis-refinery-rf04-rf05-v01\tmp'
$receiptRoot = Join-Path $attemptRoot 'receipts\resource'
$measurementsRoot = Join-Path $attemptRoot 'measurements'
$logRoot = Join-Path $receiptRoot 'logs'
$ledgerPath = Join-Path $receiptRoot 'execution-ledger.jsonl'
$baselinePath = Join-Path $receiptRoot 'resource-baseline-v01.json'
$helperPath = Join-Path $PSScriptRoot 'WinJobRunner.cs'
$mutex = [Threading.Mutex]::new($false, 'Local\genesis-refinery-rf04-rf05-v01-bounded-cargo')
$lockHeld = $false
$environmentCaptured = $false
$oldEnvironment = @{}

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
    if (-not $mutex.WaitOne(0)) { throw 'Another RF04/RF05 supervised build is active.' }
    $lockHeld = $true
    if ($CargoArgs -notcontains '--locked' -or $CargoArgs -notcontains '--offline') {
        throw 'Every supervised Cargo invocation must include --locked and --offline.'
    }
    $null = New-Item -ItemType Directory -Path $receiptRoot -Force
    $null = New-Item -ItemType Directory -Path $logRoot -Force
    if (-not (Test-Path -LiteralPath $baselinePath)) {
        $d = [IO.DriveInfo]::new('D:\')
        $c = [IO.DriveInfo]::new('C:\')
        $baseline = [ordered]@{
            schema = 'genesis.refinery.rf04-rf05.resource-baseline/v1'
            created_utc = [DateTime]::UtcNow.ToString('o')
            commit_ceiling_bytes = [UInt64](16GB)
            new_temporary_disk_ceiling_bytes = [UInt64](32GB)
            diagnostic_output_ceiling_bytes = [UInt64](2GB)
            target_root = $targetRoot
        target_physical_root = 'D:\genesis-refinery-rf04-rf05-v01\target'
            temp_root = $tempRoot
            initial_d_free_bytes = [UInt64]$d.AvailableFreeSpace
            d_volume_capacity_bytes = [UInt64]$d.TotalSize
            initial_c_free_bytes = [UInt64]$c.AvailableFreeSpace
            c_volume_capacity_bytes = [UInt64]$c.TotalSize
            initial_successor_file_bytes = Get-TreeBytes $attemptRoot
        }
        $baseline | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $baselinePath -Encoding utf8
    }
    $baseline = Get-Content -LiteralPath $baselinePath -Raw | ConvertFrom-Json
    $ledgerLines = if (Test-Path -LiteralPath $ledgerPath) { Get-Content -LiteralPath $ledgerPath } else { @() }
    [Int64]$cumulativeBeforeMs = 0
    foreach ($line in $ledgerLines) { if ($line.Trim()) { $entry = $line | ConvertFrom-Json; $cumulativeBeforeMs += [Int64]$entry.elapsed_milliseconds } }
    [Int64]$cumulativeCeilingMs = 5400000
    $safeRemainingSeconds = [Math]::Floor(($cumulativeCeilingMs - $cumulativeBeforeMs - 5000) / 1000)
    if ($safeRemainingSeconds -lt 1) { throw 'The cumulative supervised-execution allowance is exhausted.' }
    $TimeoutSeconds = [Math]::Min($TimeoutSeconds, [int]$safeRemainingSeconds)
    $cargo = (Get-Command cargo -ErrorAction Stop).Source
    $dVolume = [IO.DriveInfo]::new('D:\')
    $dFreeBefore = [UInt64]$dVolume.AvailableFreeSpace
    $dGrowthBefore = if ($dFreeBefore -lt [UInt64]$baseline.initial_d_free_bytes) {
        [UInt64]$baseline.initial_d_free_bytes - $dFreeBefore
    } else { [UInt64]0 }
    if ($dGrowthBefore -ge [UInt64]$baseline.new_temporary_disk_ceiling_bytes) {
        throw 'The approved temporary-disk ceiling is already exhausted.'
    }
    $diagBefore = (Get-TreeBytes $receiptRoot) + (Get-TreeBytes $measurementsRoot)
    if ($diagBefore -ge [UInt64]$baseline.diagnostic_output_ceiling_bytes) {
        throw 'The approved diagnostic-output ceiling is already exhausted.'
    }
    $remainingDiag = [UInt64]$baseline.diagnostic_output_ceiling_bytes - $diagBefore
    $remainingDisk = [UInt64]$baseline.new_temporary_disk_ceiling_bytes - $dGrowthBefore
    $null = New-Item -ItemType Directory -Path $targetRoot -Force
    $null = New-Item -ItemType Directory -Path $tempRoot -Force

    foreach ($name in @('CARGO_TARGET_DIR', 'CARGO_BUILD_JOBS', 'CARGO_INCREMENTAL', 'CARGO_PROFILE_RELEASE_DEBUG', 'TMP', 'TEMP')) {
        $oldEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }
    $environmentCaptured = $true
    [Environment]::SetEnvironmentVariable('CARGO_TARGET_DIR', $targetRoot, 'Process')
    [Environment]::SetEnvironmentVariable('CARGO_BUILD_JOBS', '1', 'Process')
    [Environment]::SetEnvironmentVariable('CARGO_INCREMENTAL', '0', 'Process')
    [Environment]::SetEnvironmentVariable('CARGO_PROFILE_RELEASE_DEBUG', '0', 'Process')
    [Environment]::SetEnvironmentVariable('TMP', $tempRoot, 'Process')
    [Environment]::SetEnvironmentVariable('TEMP', $tempRoot, 'Process')

    if (-not ('WinJobRunner' -as [type])) { Add-Type -Path $helperPath }
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
    $stdoutPath = Join-Path $logRoot ($stamp + '-' + $RunLabel + '.stdout.log')
    $stderrPath = Join-Path $logRoot ($stamp + '-' + $RunLabel + '.stderr.log')
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $status = 'runner_error'
    $result = $null
    $failure = $null
    try {
        $result = [WinJobRunner]::Run(
            $cargo,
            [string[]]$CargoArgs,
            $workspace,
            $stdoutPath,
            $stderrPath,
            'D:\',
            [UInt64]$baseline.initial_d_free_bytes,
            [UInt64]$baseline.commit_ceiling_bytes,
            $remainingDisk,
            $remainingDiag,
            $TimeoutSeconds
        )
        if ($result.ResourceLimitReached) { $status = 'resource_limit' }
        elseif ($result.TimedOut) { $status = 'timed_out' }
        elseif ($result.ExitCode -eq 0) { $status = 'completed' }
        else { $status = 'command_failed' }
    } catch {
        $failure = $_.Exception.Message
    } finally { $watch.Stop() }
    $diagAfter = (Get-TreeBytes $receiptRoot) + (Get-TreeBytes $measurementsRoot)
    $successorAfter = Get-TreeBytes $attemptRoot
    $cGrowth = [UInt64]0
    if ($successorAfter -gt [UInt64]$baseline.initial_successor_file_bytes) {
        $cGrowth = $successorAfter - [UInt64]$baseline.initial_successor_file_bytes
    }
    $dFreeAfter = [UInt64]$dVolume.AvailableFreeSpace
    $dGrowthAfter = if ($dFreeAfter -lt [UInt64]$baseline.initial_d_free_bytes) {
        [UInt64]$baseline.initial_d_free_bytes - $dFreeAfter
    } else { [UInt64]0 }
    $record = [ordered]@{
        schema = 'genesis.refinery.rf04-rf05.resource-event/v1'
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
        sampled_peak_process_group_private_bytes = if ($result) { [UInt64]$result.PeakProcessGroupPrivateBytes } else { $null }
        sampled_peak_process_group_working_set_bytes = if ($result) { [UInt64]$result.PeakProcessGroupWorkingSetBytes } else { $null }
        process_memory_sample_count = if ($result) { [UInt32]$result.ProcessMemorySampleCount } else { $null }
        job_limit_readback_matches = if ($result) { [bool]$result.LimitConfigurationReadbackMatches } else { $false }
        new_temporary_disk_ceiling_bytes = [UInt64]$baseline.new_temporary_disk_ceiling_bytes
        peak_d_volume_growth_bytes = if ($result) { [UInt64]$result.PeakDiskGrowthBytes } else { $null }
        d_volume_growth_after_bytes = $dGrowthAfter
        successor_file_tree_growth_bytes_after = $cGrowth
        diagnostic_output_ceiling_bytes = [UInt64]$baseline.diagnostic_output_ceiling_bytes
        diagnostic_output_bytes_after = $diagAfter
        cumulative_execution_ceiling_milliseconds = $cumulativeCeilingMs
        cumulative_execution_before_milliseconds = $cumulativeBeforeMs
        cumulative_execution_after_milliseconds = $cumulativeBeforeMs + $watch.ElapsedMilliseconds
        target_root = $targetRoot
        target_physical_root = 'D:\genesis-refinery-rf04-rf05-v01\target'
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
        foreach ($name in $oldEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $oldEnvironment[$name], 'Process')
        }
    }
    if ($lockHeld) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}


