param(
    [Parameter(Mandatory=$true)][string]$StepName,
    [Parameter(Mandatory=$true)][string]$Executable,
    [Parameter(Mandatory=$false)][string[]]$Args = @(),
    [Parameter(Mandatory=$true)][string]$WorkingDir,
    [Parameter(Mandatory=$true)][double]$ForecastCpu,
    [Parameter(Mandatory=$true)][double]$ForecastWall,
    [Parameter(Mandatory=$false)][uint32]$MaxProcesses = 1,
    [Parameter(Mandatory=$false)][int]$MaxThreadsGuard = 2,
    [Parameter(Mandatory=$false)][string]$TerminateOnMarker = ""
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$nativeDir = $PSScriptRoot
$ledgerPath = Join-Path $nativeDir 'RESOURCE-LEDGER-V05.json'
$ledger = Get-Content -Raw $ledgerPath | ConvertFrom-Json

if ($ledger.remaining_cpu_seconds -lt $ForecastCpu) {
    throw "Budget forecast halt: remaining CPU ($($ledger.remaining_cpu_seconds)) < forecast ($ForecastCpu) for $StepName"
}
if ($ledger.remaining_wall_seconds -lt $ForecastWall) {
    throw "Budget forecast halt: remaining wall ($($ledger.remaining_wall_seconds)) < forecast ($ForecastWall) for $StepName"
}

$runDir = Join-Path $nativeDir ("runs\" + $StepName)
if (Test-Path $runDir) {
    $ts = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
    $runDir = Join-Path $nativeDir ("runs\" + $StepName + "-" + $ts)
}
[IO.Directory]::CreateDirectory($runDir) | Out-Null

Add-Type -Path (Join-Path $nativeDir 'Bci02Guard.cs')

$availRam = [Bci02Guard]::AvailableMemory()
$dFree = (Get-PSDrive D).Free
if ($availRam -lt [uint64]$ledger.host_floor_bytes) {
    throw "Host RAM floor refused: $availRam < $($ledger.host_floor_bytes)"
}
if ($dFree -lt [uint64]$ledger.build_target_floor_bytes) {
    throw "D: target storage floor refused: $dFree < $($ledger.build_target_floor_bytes)"
}

$journal = [Bci02Journal]::new((Join-Path $runDir 'journal.jsonl'))
try {
    $journal.Write('preflight_admitted', (@{
        step = $StepName
        executable = $Executable
        args = $Args
        avail_ram_bytes = $availRam
        d_free_bytes = $dFree
        forecast_cpu = $ForecastCpu
        forecast_wall = $ForecastWall
        remaining_cpu_before = $ledger.remaining_cpu_seconds
        remaining_wall_before = $ledger.remaining_wall_seconds
    } | ConvertTo-Json -Compress))
    $res = [Bci02Guard]::Run(
        $journal, $Executable, [string[]]$Args, $WorkingDir,
        (Join-Path $runDir 'stdout.log'), (Join-Path $runDir 'stderr.log'),
        $ForecastCpu, $ForecastWall,
        [uint64]$ledger.host_floor_bytes, [uint64]$ledger.memory_ceiling_bytes,
        $MaxProcesses, $MaxThreadsGuard, $TerminateOnMarker
    )
} finally {
    $journal.Dispose()
}

# Conservative accounting debit (+0.1s margin as established in V04)
$debitCpu = [Math]::Round($res.CpuSeconds + 0.1, 6)
$debitWall = [Math]::Round($res.WallSeconds + 0.1, 6)

$newDebits = @($ledger.native_debits) + @([PSCustomObject]@{
    name = $StepName
    exit_code = $res.ExitCode
    guard = $res.Guard
    cpu_seconds = $debitCpu
    wall_seconds = $debitWall
    peak_rss_bytes = $res.PeakWorkingSet
    peak_threads = $res.PeakThreads
    job_total_processes = $res.JobTotalProcesses
    run_dir = $runDir
})
$ledger.native_debits = $newDebits
$ledger.cumulative_cpu_upper_seconds = [Math]::Round($ledger.cumulative_cpu_upper_seconds + $debitCpu, 6)
$ledger.cumulative_wall_upper_seconds = [Math]::Round($ledger.cumulative_wall_upper_seconds + $debitWall, 6)
$ledger.remaining_cpu_seconds = [Math]::Round($ledger.amended_cpu_ceiling_seconds - $ledger.cumulative_cpu_upper_seconds, 6)
$ledger.remaining_wall_seconds = [Math]::Round($ledger.amended_wall_ceiling_seconds - $ledger.cumulative_wall_upper_seconds, 6)

$ledger | ConvertTo-Json -Depth 6 | Set-Content -Path $ledgerPath -Encoding UTF8

if (-not [string]::IsNullOrEmpty($TerminateOnMarker)) {
    if ($res.Guard -ne "INTERRUPTION_AT_BOUNDARY") {
        throw "Expected genuine interruption at $TerminateOnMarker, got exit=$($res.ExitCode) guard=$($res.Guard)"
    }
    Write-Output "Step $StepName INTERRUPTED AT BOUNDARY OK | cpu=$debitCpu s | wall=$debitWall s | peak_rss=$($res.PeakWorkingSet) | rem_cpu=$($ledger.remaining_cpu_seconds)"
    return
}

if ($res.ExitCode -ne 0 -or $res.Guard) {
    $stderrContent = ""
    if (Test-Path (Join-Path $runDir 'stderr.log')) {
        $stderrContent = Get-Content -Raw (Join-Path $runDir 'stderr.log')
    }
    throw "Step $StepName failed (exit=$($res.ExitCode), guard=$($res.Guard)). stderr:`n$stderrContent"
}

Write-Output "Step $StepName OK | cpu=$debitCpu s | wall=$debitWall s | peak_rss=$($res.PeakWorkingSet) | threads=$($res.PeakThreads) | rem_cpu=$($ledger.remaining_cpu_seconds)"
