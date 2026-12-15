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

function Get-TextSha256([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    }
    finally { $sha.Dispose() }
}

function Get-FreePhysicalBytes {
    $os = Get-CimInstance Win32_OperatingSystem
    return [long]$os.FreePhysicalMemory * 1024
}

foreach ($path in @($RunnerExe, $SourcePath, $ModelRoot, $OrtDll, $B08Receipt, $ReceiptDirectory)) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Required path unavailable: $path" }
}
if ((Get-Item -LiteralPath $RunnerExe).PSIsContainer -or (Get-Item -LiteralPath $SourcePath).PSIsContainer -or -not (Get-Item -LiteralPath $ModelRoot).PSIsContainer) {
    throw 'Runner/source/model file or directory type check failed.'
}
$expectedOrt = '5e58353170677b13f05d867f93648c8783b11ac9146f330651d281701180c186'
$expectedB08 = '7d0b5aa33290cb84db7753ed176af6172dbd64685eea65e6984f4d33126ee645'
$actualOrt = (Get-FileHash -LiteralPath $OrtDll -Algorithm SHA256).Hash.ToLowerInvariant()
$actualB08 = (Get-FileHash -LiteralPath $B08Receipt -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualOrt -ne $expectedOrt -or $actualB08 -ne $expectedB08) { throw 'Pinned runtime or B08 receipt hash mismatch.' }

$internalReceiptPath = Join-Path $ReceiptDirectory 'forge-enoch-f03-cpu-transient-cache-r1.json'
$monitorReceiptPath = Join-Path $ReceiptDirectory 'forge-enoch-f03-cpu-cache-monitor-r1.json'
if ((Test-Path -LiteralPath $internalReceiptPath) -or (Test-Path -LiteralPath $monitorReceiptPath)) {
    throw 'Refusing to overwrite a prior CPU cache attempt receipt.'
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
$startReceiptPath = Join-Path $ReceiptDirectory 'forge-enoch-f03-cpu-cache-monitor-r1-start.json'
if (Test-Path -LiteralPath $startReceiptPath) { throw 'Refusing to overwrite prior CPU cache start receipt.' }
$runnerSha = (Get-FileHash -LiteralPath $RunnerExe -Algorithm SHA256).Hash.ToLowerInvariant()
$start = [ordered]@{
    schema = 'phoenix_forge_enoch_f03_cpu_cache_monitor_start_v01'
    benchmark_id = 'PHOENIX_FORGE_ENOCH_F03_CPU_TRANSIENT_CACHE_R1'
    status = 'STARTED'
    source = [ordered]@{ basename = 'THE COMPLETE Enoch.txt'; bytes = 329220; sha256 = '1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df'; text_persisted = $false }
    baseline = [ordered]@{ receipt_sha256 = $expectedB08; ner_fingerprint_blake3 = 'e243fc22d87dcc5bd3be9b13e6556b5d938db4dd29bd9329379a267b1be91e1e' }
    runtime = [ordered]@{ onnxruntime_dll_sha256 = $actualOrt; model_root = $ModelRoot; provider = 'CPUExecutionProvider'; threads = 8 }
    runner = [ordered]@{ sha256 = $runnerSha }
    machine = $machine
    resource_guard = [ordered]@{ sample_interval_ms = 2000; abort_if_free_physical_bytes_below = 2147483648 }
    protocol = 'one transient cache generation; unchanged pass; single-region insertion and deletion each checked against independent clean full rebuild; changed threshold forces full dependency invalidation and is checked against a clean full rebuild'
    retention = 'only metadata receipt; no source, parsed regions, mention surfaces, cache entries, or synthetic revisions written'
}
Write-NewJson $startReceiptPath $start

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $RunnerExe
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
foreach ($arg in @('cacheprobecpu', $SourcePath, $ModelRoot, $B08Receipt, $internalReceiptPath)) { $psi.ArgumentList.Add([string]$arg) }
$psi.Environment['ORT_DYLIB_PATH'] = $OrtDll
$psi.Environment['GLINER2_DEVICE'] = 'cpu'
$null = $psi.Environment.Remove('GLINER2_STRICT_DEVICE')
$null = $psi.Environment.Remove('GLINER2_PROFILE_DIR')
$process = New-Object System.Diagnostics.Process
$process.StartInfo = $psi
$clock = [Diagnostics.Stopwatch]::StartNew()
if (-not $process.Start()) { throw 'Could not launch the pinned CPU cache probe.' }
$stdoutTask = $process.StandardOutput.ReadToEndAsync()
$stderrTask = $process.StandardError.ReadToEndAsync()
$peakWorkingSet = [long]0
$peakPrivateBytes = [long]0
$minFree = [long]::MaxValue
$samples = 0
$cpuSamples = [System.Collections.Generic.List[double]]::new()
$memoryAborted = $false
while (-not $process.WaitForExit(2000)) {
    $process.Refresh()
    $peakWorkingSet = [Math]::Max($peakWorkingSet, [long]$process.WorkingSet64)
    $peakPrivateBytes = [Math]::Max($peakPrivateBytes, [long]$process.PrivateMemorySize64)
    $samples++
    if (($samples % 3) -eq 0) {
        $freeNow = Get-FreePhysicalBytes
        $minFree = [Math]::Min($minFree, $freeNow)
        if ($freeNow -lt 2147483648) { $memoryAborted = $true; $process.Kill(); break }
    }
    if (($samples % 5) -eq 0) {
        $cpuSamples.Add([Math]::Min(100.0, 100.0 * $process.TotalProcessorTime.TotalSeconds / ([Math]::Max(0.001, $clock.Elapsed.TotalSeconds) * [Environment]::ProcessorCount)))
    }
}
$process.WaitForExit()
$clock.Stop()
$process.Refresh()
$peakWorkingSet = [Math]::Max($peakWorkingSet, [long]$process.WorkingSet64)
$peakPrivateBytes = [Math]::Max($peakPrivateBytes, [long]$process.PrivateMemorySize64)
$minFree = [Math]::Min($minFree, (Get-FreePhysicalBytes))
$stdoutText = $stdoutTask.GetAwaiter().GetResult()
$stderrText = $stderrTask.GetAwaiter().GetResult()
$runReceipt = $null
$runReceiptSha = $null
if (Test-Path -LiteralPath $internalReceiptPath) {
    $runReceiptSha = (Get-FileHash -LiteralPath $internalReceiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $runReceipt = Get-Content -LiteralPath $internalReceiptPath -Raw | ConvertFrom-Json
}
$runStatus = if ($memoryAborted) { 'ABORTED_MEMORY_GUARD' } elseif ($process.ExitCode -eq 0 -and $runReceipt -and $runReceipt.status -eq 'PASS_CPU_CACHE_PARITY_AND_FROZEN_B08') { 'PASS' } else { 'FAIL' }
$result = [ordered]@{
    schema = 'phoenix_forge_enoch_f03_cpu_cache_monitor_v01'
    benchmark_id = 'PHOENIX_FORGE_ENOCH_F03_CPU_TRANSIENT_CACHE_R1'
    status = $runStatus
    source_sha256 = '1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df'
    baseline_receipt_sha256 = $expectedB08
    runner_sha256 = $runnerSha
    machine = $machine
    process = [ordered]@{
        exit_code = $process.ExitCode
        elapsed_wall_micros = [long]($clock.Elapsed.TotalMilliseconds * 1000)
        peak_working_set_bytes = $peakWorkingSet
        peak_private_bytes = $peakPrivateBytes
        free_memory_min_bytes = $minFree
        samples = $samples
        mean_process_cpu_utilization_percent = if ($cpuSamples.Count) { [Math]::Round(($cpuSamples | Measure-Object -Average).Average, 2) } else { $null }
    }
    engine_receipt = [ordered]@{
        path = $internalReceiptPath
        sha256 = $runReceiptSha
        status = if ($runReceipt) { $runReceipt.status } else { $null }
        provider = if ($runReceipt) { $runReceipt.model.provider } else { $null }
        initial_matches_frozen_b08 = if ($runReceipt) { $runReceipt.baseline.initial_matches_frozen_b08 } else { $false }
        initial = if ($runReceipt) { $runReceipt.protocol.initial_full_generation } else { $null }
        unchanged = if ($runReceipt) { $runReceipt.protocol.unchanged_revision } else { $null }
        insertion = if ($runReceipt) { $runReceipt.protocol.single_chapter_insertion } else { $null }
        deletion = if ($runReceipt) { $runReceipt.protocol.single_chapter_content_deletion } else { $null }
        dependency_invalidation = if ($runReceipt) { $runReceipt.protocol.dependency_invalidation } else { $null }
    }
    stderr_sha256 = if ($stderrText.Length) { Get-TextSha256 $stderrText } else { $null }
    stdout_persisted = $false; stderr_persisted = $false
    source_text_persisted = $false; parsed_data_persisted = $false; mention_surfaces_persisted = $false; cache_payload_persisted = $false
}
Write-NewJson $monitorReceiptPath $result
Write-Output ('CPU F03 {0}: wall={1:N1}s, peak WS={2:N0} MiB; engine={3}' -f $runStatus, ($clock.Elapsed.TotalSeconds), ($peakWorkingSet / 1MB), $monitorReceiptPath)
if ($runStatus -ne 'PASS') { exit 2 }
