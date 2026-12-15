param(
    [Parameter(Mandatory = $true)][string]$RunnerExe,
    [Parameter(Mandatory = $true)][string]$SourcePath,
    [Parameter(Mandatory = $true)][string]$ModelRoot,
    [Parameter(Mandatory = $true)][string]$OrtDll,
    [Parameter(Mandatory = $true)][string]$B08Receipt,
    [Parameter(Mandatory = $true)][string]$ReceiptDirectory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-NewJson([string]$Path, $Value) {
    $json = $Value | ConvertTo-Json -Depth 16
    $encoding = New-Object System.Text.UTF8Encoding($false)
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
        $bytes = $encoding.GetBytes($json + "`n")
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    }
    finally { $stream.Dispose() }
}

function Get-FreePhysicalBytes {
    return [long](Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1024
}

function Get-TextSha256([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-', '').ToLowerInvariant()
    }
    finally { $sha.Dispose() }
}

foreach ($path in @($RunnerExe, $SourcePath, $ModelRoot, $OrtDll, $B08Receipt, $ReceiptDirectory)) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Required path unavailable: $path" }
}
if ((Get-Item -LiteralPath $RunnerExe).PSIsContainer -or (Get-Item -LiteralPath $SourcePath).PSIsContainer -or -not (Get-Item -LiteralPath $ModelRoot).PSIsContainer) {
    throw 'Runner/source/model type check failed.'
}

$expectedOrt = '5e58353170677b13f05d867f93648c8783b11ac9146f330651d281701180c186'
$expectedB08 = '7d0b5aa33290cb84db7753ed176af6172dbd64685eea65e6984f4d33126ee645'
$expectedSource = '1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df'
$actualOrt = (Get-FileHash -LiteralPath $OrtDll -Algorithm SHA256).Hash.ToLowerInvariant()
$actualB08 = (Get-FileHash -LiteralPath $B08Receipt -Algorithm SHA256).Hash.ToLowerInvariant()
$actualSource = (Get-FileHash -LiteralPath $SourcePath -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualOrt -ne $expectedOrt -or $actualB08 -ne $expectedB08 -or $actualSource -ne $expectedSource) {
    throw 'Pinned runtime, source, or frozen B08 receipt hash mismatch.'
}

$enginePath = Join-Path $ReceiptDirectory 'forge-enoch-f03-cpu-cache-edit-benchmark-r1.json'
$startPath = Join-Path $ReceiptDirectory 'forge-enoch-f03-cpu-cache-edit-monitor-r1-start.json'
$monitorPath = Join-Path $ReceiptDirectory 'forge-enoch-f03-cpu-cache-edit-monitor-r1.json'
foreach ($path in @($enginePath, $startPath, $monitorPath)) {
    if (Test-Path -LiteralPath $path) { throw "Refusing to overwrite prior attempt: $path" }
}

$computer = Get-CimInstance Win32_ComputerSystem
$processor = Get-CimInstance Win32_Processor | Select-Object -First 1
$os = Get-CimInstance Win32_OperatingSystem
$machine = [ordered]@{
    observed_local = [DateTimeOffset]::Now.ToString('o')
    cpu_name = $processor.Name.Trim()
    physical_cores = [int]$processor.NumberOfCores
    logical_processors = [int]$processor.NumberOfLogicalProcessors
    total_memory_bytes = [long]$computer.TotalPhysicalMemory
    free_memory_at_start_bytes = Get-FreePhysicalBytes
    os_caption = $os.Caption
    os_build = $os.BuildNumber
    active_power_scheme = (powercfg /getactivescheme | Out-String).Trim()
    provider = 'CPUExecutionProvider'
    process_priority = 'Normal'
}
$runnerSha = (Get-FileHash -LiteralPath $RunnerExe -Algorithm SHA256).Hash.ToLowerInvariant()
$start = [ordered]@{
    schema = 'phoenix_forge_enoch_f03_cpu_cache_edit_monitor_start_v01'
    benchmark_id = 'PHOENIX_FORGE_ENOCH_F03_CPU_CACHE_EDIT_BENCHMARK_R1'
    status = 'STARTED'
    source = [ordered]@{ basename = 'THE COMPLETE Enoch.txt'; bytes = 329220; sha256 = $expectedSource; text_persisted = $false }
    baseline_receipt_sha256 = $expectedB08
    runtime = [ordered]@{ onnxruntime_dll_sha256 = $actualOrt; provider = 'CPUExecutionProvider'; threads = 8 }
    runner_sha256 = $runnerSha
    machine = $machine
    resource_guard = [ordered]@{ sample_interval_ms = 2000; abort_if_free_physical_bytes_below = 2147483648 }
    protocol = 'one transient warmed baseline cache; three alternating incremental-versus-clean pairs for one chapter insertion and one chapter deletion; no raw output or parsed text retained'
    retention = 'metadata receipts only; no source revisions, parsed regions, mention surfaces, model outputs, or cache payloads written'
}
Write-NewJson $startPath $start

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $RunnerExe
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
foreach ($arg in @('cacheeditbenchcpu', $SourcePath, $ModelRoot, $B08Receipt, $enginePath)) { $psi.ArgumentList.Add([string]$arg) }
$psi.Environment['ORT_DYLIB_PATH'] = $OrtDll
$psi.Environment['GLINER2_DEVICE'] = 'cpu'
$null = $psi.Environment.Remove('GLINER2_STRICT_DEVICE')
$null = $psi.Environment.Remove('GLINER2_PROFILE_DIR')

$process = New-Object System.Diagnostics.Process
$process.StartInfo = $psi
$clock = [Diagnostics.Stopwatch]::StartNew()
if (-not $process.Start()) { throw 'Could not launch the pinned CPU cache-edit benchmark.' }
$stdoutTask = $process.StandardOutput.ReadToEndAsync()
$stderrTask = $process.StandardError.ReadToEndAsync()
$peakWs = [long]0
$peakPrivate = [long]0
$minFree = [long]::MaxValue
$samples = 0
$cpuSamples = [System.Collections.Generic.List[double]]::new()
$aborted = $false
while (-not $process.WaitForExit(2000)) {
    $process.Refresh()
    $peakWs = [Math]::Max($peakWs, [long]$process.WorkingSet64)
    $peakPrivate = [Math]::Max($peakPrivate, [long]$process.PrivateMemorySize64)
    $samples++
    if (($samples % 3) -eq 0) {
        $freeNow = Get-FreePhysicalBytes
        $minFree = [Math]::Min($minFree, $freeNow)
        if ($freeNow -lt 2147483648) { $aborted = $true; $process.Kill(); break }
    }
    if (($samples % 5) -eq 0) {
        $cpuSamples.Add([Math]::Min(100.0, 100.0 * $process.TotalProcessorTime.TotalSeconds / ([Math]::Max(0.001, $clock.Elapsed.TotalSeconds) * [Environment]::ProcessorCount)))
    }
}
$process.WaitForExit()
$clock.Stop()
$process.Refresh()
$peakWs = [Math]::Max($peakWs, [long]$process.WorkingSet64)
$peakPrivate = [Math]::Max($peakPrivate, [long]$process.PrivateMemorySize64)
$minFree = [Math]::Min($minFree, (Get-FreePhysicalBytes))
$stdout = $stdoutTask.GetAwaiter().GetResult()
$stderr = $stderrTask.GetAwaiter().GetResult()
$engine = $null
$engineSha = $null
if (Test-Path -LiteralPath $enginePath) {
    $engineSha = (Get-FileHash -LiteralPath $enginePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $engine = Get-Content -LiteralPath $enginePath -Raw | ConvertFrom-Json
}
$monitorStatus = if ($aborted) { 'ABORTED_MEMORY_GUARD' } elseif ($process.ExitCode -eq 0 -and $engine -and $engine.status -eq 'PASS_CACHE_EDIT_BENCHMARK') { 'PASS' } elseif ($engine -and $engine.status -eq 'CORRECTNESS_PASS_NO_QUALIFIED_EDIT_SPEEDUP') { 'CORRECTNESS_PASS_NO_QUALIFIED_EDIT_SPEEDUP' } else { 'FAIL' }
$result = [ordered]@{
    schema = 'phoenix_forge_enoch_f03_cpu_cache_edit_monitor_v01'
    benchmark_id = 'PHOENIX_FORGE_ENOCH_F03_CPU_CACHE_EDIT_BENCHMARK_R1'
    status = $monitorStatus
    source_sha256 = $expectedSource
    baseline_receipt_sha256 = $expectedB08
    runner_sha256 = $runnerSha
    machine = $machine
    process = [ordered]@{
        exit_code = $process.ExitCode
        elapsed_wall_micros = [long]($clock.Elapsed.TotalMilliseconds * 1000)
        peak_working_set_bytes = $peakWs
        peak_private_bytes = $peakPrivate
        free_memory_min_bytes = $minFree
        samples = $samples
        mean_process_cpu_utilization_percent = if ($cpuSamples.Count) { [Math]::Round(($cpuSamples | Measure-Object -Average).Average, 2) } else { $null }
    }
    engine_receipt = [ordered]@{
        path = $enginePath
        sha256 = $engineSha
        status = if ($engine) { $engine.status } else { $null }
        correctness_pass = if ($engine) { $engine.gates.correctness_pass } else { $false }
        performance_pass = if ($engine) { $engine.gates.performance_pass } else { $false }
        insertion = if ($engine) { $engine.protocol.insertion } else { $null }
        deletion = if ($engine) { $engine.protocol.deletion } else { $null }
    }
    stderr_sha256 = if ($stderr.Length) { Get-TextSha256 $stderr } else { $null }
    stdout_persisted = $false
    stderr_persisted = $false
    source_text_persisted = $false
    parsed_data_persisted = $false
    mention_surfaces_persisted = $false
    model_outputs_persisted = $false
    cache_payload_persisted = $false
}
Write-NewJson $monitorPath $result
Write-Output ('CPU cache-edit {0}: wall={1:N1}s peakWS={2:N0} MiB; monitor={3}' -f $monitorStatus, $clock.Elapsed.TotalSeconds, ($peakWs / 1MB), $monitorPath)
if ($monitorStatus -ne 'PASS') { exit 2 }
