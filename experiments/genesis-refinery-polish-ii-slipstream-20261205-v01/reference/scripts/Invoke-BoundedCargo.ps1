[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string[]] $CargoArgs,
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$')]
    [string] $RunLabel,
    [ValidateRange(1, 5400)]
    [int] $TimeoutSeconds = 1800,
    [ValidateRange(3, 8)]
    [int] $MinimumFreeGiB = 4,
    [ValidateRange(1, 3)]
    [int] $ReserveFreeGiB = 1
)

$ErrorActionPreference = 'Stop'
$workspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$attempt = 'genesis-inspect-ge03i-a002'
$attemptRoot = Join-Path 'D:\phoenix-target-overgraph' $attempt
$targetRoot = Join-Path $attemptRoot 'target'
$tempRoot = Join-Path $attemptRoot 'tmp'
$ledgerPath = Join-Path $workspace 'receipts\ge03i-a002\GE03I-RESOURCE-LEDGER.jsonl'
$logRoot = Join-Path $workspace 'receipts\ge03i-a002\supervised-logs'
$helperPath = Join-Path $PSScriptRoot 'WinJobRunner.cs'
$mutex = [Threading.Mutex]::new($false, 'Local\genesis-inspect-ge03i-a002-bounded-cargo')
$lockHeld = $false
$environmentCaptured = $false
$oldEnvironment = @{}

function Get-JsonLines([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return @() }
    $rows = @()
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if (-not [string]::IsNullOrWhiteSpace($line)) { $rows += ($line | ConvertFrom-Json) }
    }
    return $rows
}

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
    if (-not $mutex.WaitOne(0)) { throw 'Another bounded GE-03I command is active.' }
    $lockHeld = $true
    if ($CargoArgs -notcontains '--locked' -or $CargoArgs -notcontains '--offline') {
        throw 'Every supervised Cargo invocation must include --locked and --offline.'
    }
    $volume = [IO.DriveInfo]::new('D:\')
    $freeNow = [UInt64]$volume.AvailableFreeSpace
    $minimumFree = [UInt64]$MinimumFreeGiB * 1GB
    $reserveFree = [UInt64]$ReserveFreeGiB * 1GB
    $rows = @(Get-JsonLines $ledgerPath)
    $firstBaseline = $rows | Where-Object { $_.initial_d_free_bytes } | Select-Object -First 1
    $requiredFreeNow = if ($firstBaseline) { $reserveFree + 128MB } else { $minimumFree }
    if ($freeNow -lt $requiredFreeNow) {
        throw ('D: has {0:N2} GiB free; this runner requires at least {1:N2} GiB and will not reclaim files.' -f ($freeNow / 1GB), ($requiredFreeNow / 1GB))
    }
    if ($reserveFree -ge $freeNow) { throw 'The configured D: free-space reserve leaves no safe build capacity.' }
    if (Test-Path -LiteralPath $attemptRoot) {
        if (-not $firstBaseline) { throw 'The D: attempt path exists without its cumulative resource ledger; refusing to reuse it.' }
        $rootItem = Get-Item -LiteralPath $attemptRoot -Force
        if (($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'The D: attempt directory must not be a reparse point.' }
        foreach ($child in @($targetRoot, $tempRoot)) {
            if (Test-Path -LiteralPath $child) {
                $childItem = Get-Item -LiteralPath $child -Force
                if (($childItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw ('The build path must not be a reparse point: ' + $child) }
            }
        }
    }

    $priorMilliseconds = [Int64](($rows | Measure-Object -Property elapsed_milliseconds -Sum).Sum)
    $ledgerDiagnosticBytes = [UInt64](($rows | Measure-Object -Property diagnostic_bytes -Sum).Sum)
    $diagnosticBefore = [UInt64](Get-TreeBytes $logRoot)
    $priorDiagnosticBytes = [Math]::Max($ledgerDiagnosticBytes, $diagnosticBefore)
    $initialFree = if ($firstBaseline) { [UInt64]$firstBaseline.initial_d_free_bytes } else { $freeNow }
    $usedGrowth = if ($freeNow -lt $initialFree) { $initialFree - $freeNow } else { [UInt64]0 }
    $growthCeiling = [Math]::Min([UInt64](8GB), $initialFree - $reserveFree)
    if ($usedGrowth -ge $growthCeiling) { throw 'The accumulated D: growth reached its reserved attempt ceiling.' }
    $remainingSeconds = [Math]::Floor((5400000 - $priorMilliseconds) / 1000)
    if ($remainingSeconds -lt 1) { throw 'The 5,400-second cumulative execution limit is exhausted.' }
    $effectiveTimeout = [Math]::Min($TimeoutSeconds, [int]$remainingSeconds)
    if ($priorDiagnosticBytes -ge 1GB) { throw 'The 1 GiB cumulative diagnostic-output limit is exhausted.' }
    $remainingDiagnostics = [UInt64](1GB) - $priorDiagnosticBytes
    if (-not (Test-Path -LiteralPath $attemptRoot)) { [void](New-Item -ItemType Directory -Path $attemptRoot) }
    if (-not (Test-Path -LiteralPath $tempRoot)) { [void](New-Item -ItemType Directory -Path $tempRoot) }
    if (-not (Test-Path -LiteralPath $targetRoot)) { [void](New-Item -ItemType Directory -Path $targetRoot) }
    if (-not (Test-Path -LiteralPath $logRoot)) { [void](New-Item -ItemType Directory -Path $logRoot) }
    if (-not $firstBaseline) {
        Write-Ledger ([ordered]@{
            schema = 'genesis.ge03i.resource-baseline/v1'
            attempt = 'genesis-standalone-ge03i-20261204-a002'
            timestamp_utc = [DateTime]::UtcNow.ToString('o')
            initial_d_free_bytes = $initialFree
            d_volume_capacity_bytes = [UInt64]$volume.TotalSize
            d_free_reserve_bytes = $reserveFree
            d_growth_ceiling_bytes = $growthCeiling
            host_available_physical_bytes_before = [UInt64]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1KB)
            elapsed_milliseconds = 0
            diagnostic_bytes = 0
            target_directory = $targetRoot
            temp_directory = $tempRoot
        })
    }

    foreach ($name in @('CARGO_TARGET_DIR', 'TMP', 'TEMP')) { $oldEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    $environmentCaptured = $true
    [Environment]::SetEnvironmentVariable('CARGO_TARGET_DIR', $targetRoot, 'Process')
    [Environment]::SetEnvironmentVariable('TMP', $tempRoot, 'Process')
    [Environment]::SetEnvironmentVariable('TEMP', $tempRoot, 'Process')
    $cargo = (Get-Command cargo -ErrorAction Stop).Source
    $watch = [Diagnostics.Stopwatch]::StartNew()
    if (-not ('WinJobRunner' -as [type])) { Add-Type -Path $helperPath }

    $safeLabel = $RunLabel
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
    $stdoutPath = Join-Path $logRoot ($stamp + '-' + $safeLabel + '.stdout.log')
    $stderrPath = Join-Path $logRoot ($stamp + '-' + $safeLabel + '.stderr.log')
    $availablePhysicalBefore = [UInt64]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1KB)
    $status = 'runner_error'
    $exitCode = $null
    $peakCommit = [UInt64]0
    $peakGrowth = $usedGrowth
    $diagnosticBytes = [UInt64]0
    $timedOut = $false
    $limitReached = $false
    $failure = $null
    try {
        $result = [WinJobRunner]::Run(
            $cargo,
            [string[]]$CargoArgs,
            $workspace,
            $stdoutPath,
            $stderrPath,
            'D:\',
            $initialFree,
            [UInt64](3584MB),
            [UInt64]$growthCeiling,
            $remainingDiagnostics,
            $effectiveTimeout
        )
        $exitCode = [UInt32]$result.ExitCode
        $peakCommit = [UInt64]$result.PeakJobCommitBytes
        $peakGrowth = [UInt64]$result.PeakDiskGrowthBytes
        $diagnosticBytes = [UInt64]$result.DiagnosticBytes
        $timedOut = [bool]$result.TimedOut
        $limitReached = [bool]$result.ResourceLimitReached
        if ($timedOut) { $status = 'timed_out' }
        elseif ($limitReached) { $status = 'resource_limit' }
        elseif ($exitCode -eq 0) { $status = 'completed' }
        else { $status = 'command_failed' }
    }
    catch { $failure = $_.Exception.Message }
    finally { $watch.Stop() }

    $diagnosticBytes = [UInt64](Get-TreeBytes $logRoot) - $diagnosticBefore
    $record = [ordered]@{
        schema = 'genesis.ge03i.resource-event/v1'
        attempt = 'genesis-standalone-ge03i-20261204-a002'
        run_label = $RunLabel
        timestamp_utc = [DateTime]::UtcNow.ToString('o')
        working_directory = $workspace
        command = @('cargo') + @($CargoArgs)
        status = $status
        exit_code = $exitCode
        error = $failure
        elapsed_milliseconds = $watch.ElapsedMilliseconds
        cumulative_elapsed_milliseconds_before = $priorMilliseconds
        timeout_seconds = $effectiveTimeout
        timed_out = $timedOut
        resource_limit_reached = $limitReached
        job_commit_limit_bytes = [UInt64](3584MB)
        peak_job_commit_bytes = $peakCommit
        initial_d_free_bytes = $initialFree
        d_volume_capacity_bytes = [UInt64]$volume.TotalSize
        d_free_bytes_before = $freeNow
        peak_d_growth_bytes_from_attempt_start = $peakGrowth
        d_growth_ceiling_bytes = $growthCeiling
        d_free_reserve_bytes = $reserveFree
        diagnostic_bytes_this_command = $diagnosticBytes
        diagnostic_bytes = $diagnosticBytes
        diagnostic_bytes_cumulative_before = $priorDiagnosticBytes
        diagnostic_limit_bytes = [UInt64]1GB
        target_directory = $targetRoot
        temp_directory = $tempRoot
        host_available_physical_bytes_before = $availablePhysicalBefore
        stdout_path = $stdoutPath
        stderr_path = $stderrPath
    }
    Write-Ledger $record
    if ($failure) { throw $failure }
    if ($status -in @('timed_out', 'resource_limit')) { exit 5 }
    if ($exitCode -ne 0) { exit [Math]::Min([int]$exitCode, 255) }
}
finally {
    if ($environmentCaptured) {
        foreach ($name in @('CARGO_TARGET_DIR', 'TMP', 'TEMP')) {
            [Environment]::SetEnvironmentVariable($name, $oldEnvironment[$name], 'Process')
        }
    }
    if ($lockHeld) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
