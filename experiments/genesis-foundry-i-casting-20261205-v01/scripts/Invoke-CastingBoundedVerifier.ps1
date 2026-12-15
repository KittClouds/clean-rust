[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $Executable,
    [Parameter(Mandatory = $true)] [string[]] $Arguments,
    [Parameter(Mandatory = $true)] [string] $RunLabel,
    [ValidateRange(1, 5400)] [int] $TimeoutSeconds = 900
)

$ErrorActionPreference = 'Stop'
$attemptRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$receiptRoot = Join-Path $attemptRoot 'receipts'
$resourceRoot = Join-Path $receiptRoot 'resource'
$logRoot = Join-Path $resourceRoot 'logs'
$ledgerPath = Join-Path $resourceRoot 'execution-ledger.jsonl'
$baselinePath = Join-Path $resourceRoot 'resource-baseline-v01.json'
$preflightPath = Join-Path $receiptRoot 'CASTING-PREFLIGHT-V01.json'
$helperPath = Join-Path $PSScriptRoot 'WinJobRunner.cs'
$workspace = Join-Path $attemptRoot 'workspace'

function Get-TreeBytes([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return [UInt64]0 }
    [UInt64]$sum = 0
    Get-ChildItem -LiteralPath $Path -File -Recurse -Force | ForEach-Object { $sum += [UInt64]$_.Length }
    return $sum
}

function Write-Ledger([object] $Record) {
    $line = (ConvertTo-Json -InputObject $Record -Compress -Depth 12) + "`n"
    $bytes = ([Text.UTF8Encoding]::new($false)).GetBytes($line)
    $stream = [IO.FileStream]::new($ledgerPath, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
}

if ($RunLabel -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') { throw 'Invalid run label.' }
foreach ($path in @($baselinePath, $preflightPath, $helperPath)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing resource-control file: $path" }
}
$baseline = Get-Content -LiteralPath $baselinePath -Raw | ConvertFrom-Json
$preflight = Get-Content -LiteralPath $preflightPath -Raw | ConvertFrom-Json
$cumulativeBefore = [Int64]0
if (Test-Path -LiteralPath $ledgerPath) {
    foreach ($line in Get-Content -LiteralPath $ledgerPath) {
        if ($line.Trim()) { $cumulativeBefore += [Int64](($line | ConvertFrom-Json).elapsed_milliseconds) }
    }
}
if ($cumulativeBefore -ge [Int64]$baseline.supervised_execution_ceiling_ms) { throw 'Supervised execution allowance exhausted.' }
$drive = [IO.DriveInfo]::new('C:\')
[UInt64]$initialFree = [UInt64]$preflight.initial_c_free_bytes
[UInt64]$growthBefore = if ($drive.AvailableFreeSpace -lt $initialFree) { $initialFree - [UInt64]$drive.AvailableFreeSpace } else { [UInt64]0 }
if ($growthBefore -ge [UInt64]$baseline.new_c_growth_ceiling_bytes) { throw 'C: growth ceiling exhausted.' }
[UInt64]$diagBefore = (Get-TreeBytes $receiptRoot) + (Get-TreeBytes (Join-Path $attemptRoot 'measurements')) + (Get-TreeBytes (Join-Path $attemptRoot 'reports')) + (Get-TreeBytes (Join-Path $attemptRoot 'release'))
if ($diagBefore -ge [UInt64]$baseline.diagnostic_output_ceiling_bytes) { throw 'Diagnostic-output ceiling exhausted.' }

$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
$stdoutPath = Join-Path $logRoot "$stamp-$RunLabel.stdout.log"
$stderrPath = Join-Path $logRoot "$stamp-$RunLabel.stderr.log"
$watch = [Diagnostics.Stopwatch]::StartNew()
$result = $null
$failure = $null
try {
    Add-Type -Path $helperPath -ErrorAction Stop
    $result = [WinJobRunner]::Run(
        (Resolve-Path -LiteralPath $Executable).Path,
        $Arguments,
        $workspace,
        $stdoutPath,
        $stderrPath,
        'C:\',
        $initialFree,
        [UInt64]$baseline.commit_ceiling_bytes,
        [UInt64]$baseline.new_c_growth_ceiling_bytes,
        [UInt64]$baseline.diagnostic_output_ceiling_bytes,
        $TimeoutSeconds
    )
} catch { $failure = $_.Exception.Message }
$watch.Stop()
[UInt64]$growthAfter = if ($drive.AvailableFreeSpace -lt $initialFree) { $initialFree - [UInt64]$drive.AvailableFreeSpace } else { [UInt64]0 }
[UInt64]$diagAfter = (Get-TreeBytes $receiptRoot) + (Get-TreeBytes (Join-Path $attemptRoot 'measurements')) + (Get-TreeBytes (Join-Path $attemptRoot 'reports')) + (Get-TreeBytes (Join-Path $attemptRoot 'release'))
$status = if ($failure) { 'runner_failed' } elseif ($result.ResourceLimitReached) { 'resource_limit' } elseif ($result.TimedOut) { 'timed_out' } elseif ($result.ExitCode -eq 0) { 'passed' } else { 'failed' }
if (($growthAfter -gt [UInt64]$baseline.new_c_growth_ceiling_bytes) -or ($diagAfter -gt [UInt64]$baseline.diagnostic_output_ceiling_bytes)) { $status = 'resource_limit' }
$record = [ordered]@{
    schema = 'genesis.foundry.casting.resource-event/v1'
    run_label = $RunLabel
    timestamp_utc = [DateTime]::UtcNow.ToString('o')
    working_directory = $workspace
    command = @($Executable) + @($Arguments)
    status = $status
    exit_code = if ($result) { [UInt32]$result.ExitCode } else { $null }
    runner_error = $failure
    elapsed_milliseconds = $watch.ElapsedMilliseconds
    configured_process_group_commit_ceiling_bytes = [UInt64]$baseline.commit_ceiling_bytes
    peak_process_group_commit_bytes = if ($result) { [UInt64]$result.PeakJobCommitBytes } else { $null }
    process_memory_sampling_status = 'unavailable; Job Object peak commit is enforced/read back'
    job_limit_readback_matches = if ($result) { [bool]$result.LimitConfigurationReadbackMatches } else { $false }
    peak_c_growth_bytes = if ($result) { [UInt64]$result.PeakDiskGrowthBytes } else { $growthAfter }
    c_growth_before_bytes = $growthBefore
    c_growth_after_bytes = $growthAfter
    diagnostic_output_ceiling_bytes = [UInt64]$baseline.diagnostic_output_ceiling_bytes
    diagnostic_output_bytes_before = $diagBefore
    diagnostic_output_bytes_after = $diagAfter
    cumulative_execution_before_milliseconds = $cumulativeBefore
    cumulative_execution_after_milliseconds = $cumulativeBefore + $watch.ElapsedMilliseconds
    stdout_path = $stdoutPath
    stderr_path = $stderrPath
}
Write-Ledger $record
$record | ConvertTo-Json -Compress -Depth 12
if ($status -ne 'passed') { exit 1 }
