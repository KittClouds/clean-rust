param(
    [Parameter(Mandatory=$true)][string]$Workspace,
    [Parameter(Mandatory=$true)][string]$TargetDirectory,
    [Parameter(Mandatory=$true)][string]$LogPrefix,
    [Parameter(Mandatory=$true)][string]$ReceiptPath,
    [Parameter(Mandatory=$true)][string[]]$CargoArguments
)
$ErrorActionPreference = 'Stop'
$requiredTarget = 'D:\abyss-chiasma-bci01-target'
$minimumFree = [int64]4294967296
$minimumMemory = [int64]6442450944
$rssCeiling = [int64]2147483648
$cpuCeilingSeconds = 1800.0
$wallCeilingSeconds = 3600.0
$workspace = (Resolve-Path -LiteralPath $Workspace).Path
$targetResolved = [System.IO.Path]::GetFullPath($TargetDirectory)
if ($targetResolved -ne [System.IO.Path]::GetFullPath($requiredTarget)) { throw "Target must be explicitly bound to $requiredTarget" }
$manifestArgumentPresent = $false
for ($i=0; $i -lt $CargoArguments.Length; $i++) {
    if ($CargoArguments[$i] -eq '--target-dir' -and $i+1 -lt $CargoArguments.Length -and [System.IO.Path]::GetFullPath($CargoArguments[$i+1]) -eq $targetResolved) { $manifestArgumentPresent = $true }
}
if (-not $manifestArgumentPresent) { throw 'Cargo argument list must explicitly include --target-dir D:\abyss-chiasma-bci01-target' }
$manifestPresent = $false
for ($i=0; $i -lt $CargoArguments.Length; $i++) {
    if ($CargoArguments[$i] -eq '--manifest-path' -and $i+1 -lt $CargoArguments.Length -and $CargoArguments[$i+1].EndsWith('\Cargo.toml')) { $manifestPresent = $true }
}
if (-not $manifestPresent) { throw 'Cargo argument list must explicitly identify the CHIASMA manifest' }
$d = Get-PSDrive -Name D
$os = Get-CimInstance Win32_OperatingSystem
$freeAtStart = [int64]$d.Free
$memoryAtStart = [int64]$os.FreePhysicalMemory * 1024
if ($freeAtStart -lt $minimumFree) { throw "D: free-space gate failed ($freeAtStart bytes); no Cargo process started" }
if ($memoryAtStart -lt $minimumMemory) { throw "Available-memory gate failed ($memoryAtStart bytes); no Cargo process started" }
$env:CARGO_TARGET_DIR = $targetResolved
$stdoutPath = "$LogPrefix.stdout.txt"
$stderrPath = "$LogPrefix.stderr.txt"
$quoted = foreach ($argument in $CargoArguments) { '"' + $argument.Replace('"','\"') + '"' }
$argumentLine = $quoted -join ' '
$started = [DateTime]::UtcNow
$watch = [System.Diagnostics.Stopwatch]::StartNew()
$process = Start-Process -FilePath 'cargo.exe' -ArgumentList $argumentLine -WorkingDirectory $workspace -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
$rootId = [int]$process.Id
$peakTreeRss = [int64]0
$minimumAvailableMemory = $memoryAtStart
$peakCpuSeconds = [double]0
$guard = 'within_limits'
$sampleCount = 0
while (-not $process.HasExited) {
    $rows = @(Get-CimInstance Win32_Process)
    $ids = [System.Collections.Generic.HashSet[int]]::new()
    [void]$ids.Add($rootId)
    $changed = $true
    while ($changed) {
        $changed = $false
        foreach ($row in $rows) {
            $parent = [int]$row.ParentProcessId
            $child = [int]$row.ProcessId
            if ($ids.Contains($parent) -and -not $ids.Contains($child)) { [void]$ids.Add($child); $changed = $true }
        }
    }
    $treeRows = @($rows | Where-Object { $ids.Contains([int]$_.ProcessId) })
    $rss = [int64](($treeRows | Measure-Object -Property WorkingSetSize -Sum).Sum)
    if ($rss -gt $peakTreeRss) { $peakTreeRss = $rss }
    $processes = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $ids.Contains([int]$_.Id) })
    $cpu = [double](($processes | Measure-Object -Property CPU -Sum).Sum)
    if ($cpu -gt $peakCpuSeconds) { $peakCpuSeconds = $cpu }
    $nowOs = Get-CimInstance Win32_OperatingSystem
    $available = [int64]$nowOs.FreePhysicalMemory * 1024
    if ($available -lt $minimumAvailableMemory) { $minimumAvailableMemory = $available }
    $sampleCount++
    if ($rss -gt $rssCeiling) { $guard = 'incremental_rss_ceiling'; break }
    if ($cpu -gt $cpuCeilingSeconds) { $guard = 'cpu_ceiling'; break }
    if ($watch.Elapsed.TotalSeconds -gt $wallCeilingSeconds) { $guard = 'wall_clock_ceiling'; break }
    if ($available -lt $minimumMemory) { $guard = 'available_memory_floor'; break }
    Start-Sleep -Milliseconds 100
    $process.Refresh()
}
if ($guard -ne 'within_limits') {
    $rows = @(Get-CimInstance Win32_Process)
    $ids = [System.Collections.Generic.HashSet[int]]::new()
    [void]$ids.Add($rootId)
    $changed = $true
    while ($changed) {
        $changed = $false
        foreach ($row in $rows) { if ($ids.Contains([int]$row.ParentProcessId) -and -not $ids.Contains([int]$row.ProcessId)) { [void]$ids.Add([int]$row.ProcessId); $changed = $true } }
    }
    foreach ($id in @($ids)) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue }
} else {
    $process.WaitForExit()
}
$watch.Stop()
$exitCode = if ($process.HasExited) { $process.ExitCode } else { 124 }
$receipt = [ordered]@{
    schema='CHIASMA-BCI01-GUARDED-CARGO-INVOCATION-V01';
    utc_started=$started.ToString('o');
    workspace=$workspace;
    target_directory=$targetResolved;
    cargo_arguments=$CargoArguments;
    free_space_start_bytes=$freeAtStart;
    available_memory_start_bytes=$memoryAtStart;
    minimum_available_memory_sampled_bytes=$minimumAvailableMemory;
    peak_process_tree_working_set_sampled_bytes=$peakTreeRss;
    cpu_seconds_sampled_upper_bound=$peakCpuSeconds;
    wall_seconds=$watch.Elapsed.TotalSeconds;
    sample_count=$sampleCount;
    resource_guard=$guard;
    exit_code=$exitCode;
    stdout_path=$stdoutPath;
    stderr_path=$stderrPath
}
$receipt | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $ReceiptPath -Encoding utf8
Get-Content -LiteralPath $stdoutPath -ErrorAction SilentlyContinue
Get-Content -LiteralPath $stderrPath -ErrorAction SilentlyContinue
if ($guard -ne 'within_limits') { throw "Guard stopped Cargo: $guard" }
if ($exitCode -ne 0) { throw "Cargo exited with code $exitCode" }
