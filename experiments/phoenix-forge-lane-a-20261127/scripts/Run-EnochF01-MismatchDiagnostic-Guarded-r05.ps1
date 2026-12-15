param(
    [Parameter(Mandatory = $true)][ValidatePattern('^r[0-9]+$')][string]$RunId,
    [ValidateRange(3, 12)][int]$IdleSamples = 3,
    [ValidateRange(2, 30)][int]$IdleSampleSeconds = 5,
    [ValidateRange(1024, 16384)][int]$MinimumFreeMemoryMiB = 2048,
    [ValidateRange(1024, 16384)][int]$MinimumFreeGpuMemoryMiB = 4096,
    [ValidateRange(0, 120)][int]$WaitForIdleMinutes = 0
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-NewJson([string]$Path, $Value) {
    $json = $Value | ConvertTo-Json -Depth 20
    $encoding = New-Object System.Text.UTF8Encoding($false)
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
        $bytes = $encoding.GetBytes($json + "`n")
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    }
    finally { $stream.Dispose() }
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-JsonSha256($Value) {
    $json = ConvertTo-Json -InputObject $Value -Depth 10 -Compress
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($json)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-RuntimeDependencyPins([string[]]$Directories) {
    $rows = @()
    foreach ($directory in $Directories) {
        Get-ChildItem -LiteralPath $directory -Filter '*.dll' -File | Sort-Object Name | ForEach-Object {
            $rows += [ordered]@{
                directory = if ($directory -like '*\cu13\*') { 'cuda13' } else { 'cudnn9' }
                name = $_.Name
                bytes = [long]$_.Length
                sha256 = Get-Sha256 $_.FullName
            }
        }
    }
    return $rows
}

function Get-FreePhysicalBytes {
    return [long](Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1024
}

function Get-GpuSnapshot {
    $raw = & nvidia-smi --query-gpu=timestamp,utilization.gpu,memory.used,memory.total,power.draw --format=csv,noheader 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $raw) { throw 'nvidia-smi telemetry unavailable; refusing to start an unmonitored GPU run.' }
    $rows = @()
    foreach ($line in $raw) {
        $parts = @(([string]$line).Split(','))
        if ($parts.Count -lt 5) { throw 'Unexpected nvidia-smi telemetry shape.' }
        $util = [int](([string]$parts[1]).Trim() -replace ' %$', '')
        $mem = [int](([string]$parts[2]).Trim() -replace ' MiB$', '')
        $total = [int](([string]$parts[3]).Trim() -replace ' MiB$', '')
        $powerText = ([string]$parts[4]).Trim() -replace ' W$', ''
        $power = 0.0
        [void][double]::TryParse($powerText, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$power)
        $rows += [ordered]@{ timestamp = ([string]$parts[0]).Trim(); utilization_percent = $util; memory_used_mib = $mem; memory_total_mib = $total; memory_free_mib = ($total - $mem); power_watts = $power }
    }
    return ,$rows
}

function Quote-ProcessArgument([string]$Value) {
    $escaped = $Value.Replace('"', '\"')
    return '"' + $escaped + '"'
}

$experimentRoot = Split-Path -Parent $PSScriptRoot
$receiptDir = Join-Path $experimentRoot 'receipts'
$runnerPath = Join-Path $experimentRoot 'artifacts\forge-enoch-f01-gpu-mismatch-diagnostic-r1.exe'
$sourcePath = 'D:\1-story\1-Notes Central\1- Core story\Newest Data\1-clean data\Lore\part 2\World\1-rewrite\!1-notes\! V5 rewite\E notes\F notes\THE COMPLETE Enoch.txt'
$modelRoot = 'D:\phoenix-models\gliner2.5-base-v1-onnx-a639bad'
$b08Path = Join-Path $receiptDir 'forge-enoch-forge-transient-b08-r3.json'
$ortDir = 'D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-nuget\extracted\runtimes\win-x64\native'
$ortPath = Join-Path $ortDir 'onnxruntime.dll'
$providerPath = Join-Path $ortDir 'onnxruntime_providers_cuda.dll'
$sharedPath = Join-Path $ortDir 'onnxruntime_providers_shared.dll'
$cudaBin = 'D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-python\nvidia\cu13\bin\x86_64'
$cudnnBin = 'D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-python\nvidia\cudnn\bin'
$runtimeBinPaths = @($cudaBin, $cudnnBin)
$outputPath = Join-Path $receiptDir ("forge-enoch-f01-gpu-mismatch-diagnostic-{0}.json" -f $RunId)
$startPath = Join-Path $receiptDir ("forge-enoch-f01-gpu-mismatch-diagnostic-{0}-start.json" -f $RunId)
$resourcePath = Join-Path $receiptDir ("forge-enoch-f01-gpu-mismatch-diagnostic-{0}-resource.json" -f $RunId)
$bindingPath = Join-Path $receiptDir ("forge-enoch-f01-gpu-mismatch-diagnostic-{0}-controller-binding.json" -f $RunId)

foreach ($path in @($outputPath, $startPath, $resourcePath, $bindingPath)) {
    if (Test-Path -LiteralPath $path) { throw "Refusing to overwrite prior attempt artifact: $path" }
}
foreach ($path in @($runnerPath, $sourcePath, $modelRoot, $b08Path, $ortPath, $providerPath, $sharedPath)) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Required pinned input is unavailable: $path" }
}
foreach ($directory in $runtimeBinPaths) {
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) { throw "Pinned runtime library directory is unavailable: $directory" }
}
foreach ($name in @('cublas64_13.dll', 'cublasLt64_13.dll', 'cudart64_13.dll')) {
    if (-not (Test-Path -LiteralPath (Join-Path $cudaBin $name) -PathType Leaf)) { throw "Required CUDA 13 dependency is missing: $name" }
}
if (-not (Test-Path -LiteralPath (Join-Path $cudnnBin 'cudnn64_9.dll') -PathType Leaf)) { throw 'Required cuDNN 9 dependency is missing.' }
if ((Get-Item -LiteralPath $modelRoot).PSIsContainer -ne $true) { throw 'Pinned model root is not a directory.' }

$pins = [ordered]@{
    runner_sha256 = Get-Sha256 $runnerPath
    source_sha256 = Get-Sha256 $sourcePath
    b08_sha256 = Get-Sha256 $b08Path
    ort_sha256 = Get-Sha256 $ortPath
    cuda_provider_sha256 = Get-Sha256 $providerPath
    shared_provider_sha256 = Get-Sha256 $sharedPath
}
$expected = @{
    runner_sha256 = '6c731b57069a37755283fa21663431876a210e0ba36ba58188d2c46eb0c74816'
    source_sha256 = '1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df'
    b08_sha256 = '7d0b5aa33290cb84db7753ed176af6172dbd64685eea65e6984f4d33126ee645'
    ort_sha256 = 'ed0de29f6579482eb2d54674a5e51b77761e195a5e0d70dbadc916ab925a9ec1'
    cuda_provider_sha256 = '9b4e3abd26420845561c548d48adb80dde730e8d585b8f9c7a2d14cddc806eaa'
    shared_provider_sha256 = '7ee69db9b57ce7279fd0a3b2c2ecb262de2509faeaf48de65a73415f9a0ca6f9'
}
foreach ($name in $expected.Keys) {
    if ($pins[$name] -ne $expected[$name]) { throw "Pinned input mismatch: $name" }
}

$sourceItem = Get-Item -LiteralPath $sourcePath
$os = Get-CimInstance Win32_OperatingSystem
$computer = Get-CimInstance Win32_ComputerSystem
$processor = Get-CimInstance Win32_Processor | Select-Object -First 1
$power = (powercfg /getactivescheme | Out-String).Trim()
$controllerSha = Get-Sha256 $PSCommandPath
$runtimeDependencyPins = @(Get-RuntimeDependencyPins $runtimeBinPaths)
$runtimeDependencyPinSha = Get-JsonSha256 $runtimeDependencyPins
$binding = [ordered]@{
    schema = 'phoenix_forge_enoch_f01_mismatch_diagnostic_controller_binding_v01'
    run_id = $RunId
    controller_version = 'r05'
    controller_sha256 = $controllerSha
    runner_sha256 = $pins.runner_sha256
    source_sha256 = $pins.source_sha256
    b08_sha256 = $pins.b08_sha256
    runtime_dependency_count = $runtimeDependencyPins.Count
    runtime_dependency_pins_sha256 = $runtimeDependencyPinSha
    created_local = [DateTimeOffset]::Now.ToString('o')
}
Write-NewJson $bindingPath $binding
$start = [ordered]@{
    schema = 'phoenix_forge_enoch_f01_mismatch_diagnostic_start_v01'
    run_id = $RunId
    controller_version = 'r05'
    controller_sha256 = $controllerSha
    observed_local = [DateTimeOffset]::Now.ToString('o')
    status = 'WAITING_FOR_GPU_PREFLIGHT'
    corpus = [ordered]@{ basename = $sourceItem.Name; bytes = $sourceItem.Length; sha256 = $pins.source_sha256; content_retained = $false }
    frozen_reference_sha256 = $pins.b08_sha256
    runtime = [ordered]@{ version = '1.30.0-nuget-windows-gpu-build4'; ort_sha256 = $pins.ort_sha256; cuda_provider_sha256 = $pins.cuda_provider_sha256; shared_provider_sha256 = $pins.shared_provider_sha256; dependency_directories = $runtimeBinPaths; dependency_pins = $runtimeDependencyPins; dependency_pins_sha256 = $runtimeDependencyPinSha }
    runner_sha256 = $pins.runner_sha256
    machine = [ordered]@{ cpu = $processor.Name.Trim(); physical_cores = [int]$processor.NumberOfCores; logical_processors = [int]$processor.NumberOfLogicalProcessors; total_ram_bytes = [long]$computer.TotalPhysicalMemory; free_ram_bytes = Get-FreePhysicalBytes; os = $os.Caption; os_build = $os.BuildNumber; power_plan = $power }
    protocol = 'Strict CPU then strict CUDA at the frozen 0.5 threshold; classify mismatches by same-span label disagreement, boundary shift, and different span. No timing ranking or threshold search.'
    gpu_wait = [ordered]@{ maximum_minutes = $WaitForIdleMinutes; consecutive_quiet_samples_required = $IdleSamples; sample_interval_seconds = $IdleSampleSeconds; max_gpu_utilization_percent = 5; minimum_free_gpu_memory_mib = $MinimumFreeGpuMemoryMiB }
    retention = [ordered]@{ source_or_parsed_data_saved = $false; mention_surfaces_saved = $false; raw_model_outputs_saved = $false; logs_saved = $false; metadata_receipts_only = $true }
}
Write-NewJson $startPath $start

$snapshots = @()
$isQuiet = $false
$quietStreak = 0
$sampleIndex = 0
$deadline = [DateTimeOffset]::Now.AddMinutes($WaitForIdleMinutes)
while ($true) {
    if ($WaitForIdleMinutes -gt 0 -and [DateTimeOffset]::Now -ge $deadline) { break }
    $current = Get-GpuSnapshot
    $snapshots += $current
    $sampleIndex++
    $sampleQuiet = $true
    foreach ($gpu in $current) {
        if ($gpu.utilization_percent -gt 5 -or $gpu.memory_free_mib -lt $MinimumFreeGpuMemoryMiB) { $sampleQuiet = $false }
    }
    if ($sampleQuiet) { $quietStreak++ } else { $quietStreak = 0 }
    if ($quietStreak -ge $IdleSamples) { $isQuiet = $true; break }
    if ($WaitForIdleMinutes -eq 0 -and $sampleIndex -ge $IdleSamples) { break }
    if (($sampleIndex % 6) -eq 0) {
        $lastUtil = 0
        foreach ($gpu in $current) { if ($gpu.utilization_percent -gt $lastUtil) { $lastUtil = $gpu.utilization_percent } }
        Write-Output ("{0}: waiting for a quiet GPU window; latest utilization {1} percent, quiet streak {2}/{3}." -f $RunId, $lastUtil, $quietStreak, $IdleSamples)
    }
    Start-Sleep -Seconds $IdleSampleSeconds
}
$gpuModel = (Get-CimInstance Win32_VideoController | Select-Object -First 1).Name
$minimumFreeBytes = [long]$MinimumFreeMemoryMiB * 1024L * 1024L
$minimumFreeGpuBytes = [long]$MinimumFreeGpuMemoryMiB * 1024L * 1024L
$freeAtStart = Get-FreePhysicalBytes
$resultStatus = if ($WaitForIdleMinutes -gt 0) { 'DEFERRED_GPU_BUSY_TIMEOUT' } else { 'DEFERRED_GPU_BUSY' }
$engineExitCode = $null
$engineSha = $null
$peakWorkingSet = 0L
$peakGpuMemory = 0
$maxGpuUtil = 0
$failureClass = $null
$engineReceiptStatus = $null
$runtimeDependencyPinsAfter = $null
$runtimeDependencyIntegrity = $null

if ($freeAtStart -lt $minimumFreeBytes) {
    $resultStatus = 'DEFERRED_LOW_SYSTEM_MEMORY'
} elseif ($isQuiet) {
    $arguments = @('probe130nuget', $sourcePath, $modelRoot, $b08Path, $outputPath) | ForEach-Object { Quote-ProcessArgument ([string]$_) }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $runnerPath
    $psi.Arguments = $arguments -join ' '
    $psi.WorkingDirectory = $ortDir
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['ORT_DYLIB_PATH'] = $ortPath
    $psi.EnvironmentVariables['PATH'] = ($ortDir + ';' + ($runtimeBinPaths -join ';') + ';' + $env:PATH)
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    try {
        if (-not $proc.Start()) { throw 'Could not start pinned diagnostic runner.' }
        $proc.BeginOutputReadLine()
        $proc.BeginErrorReadLine()
        while (-not $proc.HasExited) {
            Start-Sleep -Seconds 2
            $proc.Refresh()
            try { if ($proc.WorkingSet64 -gt $peakWorkingSet) { $peakWorkingSet = [long]$proc.WorkingSet64 } } catch { }
            $free = Get-FreePhysicalBytes
            if ($free -lt $minimumFreeBytes -and -not $proc.HasExited) {
                $failureClass = 'ABORTED_LOW_SYSTEM_MEMORY'
                $proc.Kill()
                break
            }
            try {
                foreach ($gpu in (Get-GpuSnapshot)) {
                    if ($gpu.memory_used_mib -gt $peakGpuMemory) { $peakGpuMemory = $gpu.memory_used_mib }
                    if ($gpu.utilization_percent -gt $maxGpuUtil) { $maxGpuUtil = $gpu.utilization_percent }
                }
            } catch { }
        }
        $proc.WaitForExit()
        $engineExitCode = [int]$proc.ExitCode
        if (Test-Path -LiteralPath $outputPath) {
            $engineSha = Get-Sha256 $outputPath
            try { $engineReceiptStatus = (Get-Content -LiteralPath $outputPath -Raw | ConvertFrom-Json -ErrorAction Stop).status } catch { $engineReceiptStatus = 'UNPARSEABLE' }
        }
        $runtimeDependencyPinsAfter = @(Get-RuntimeDependencyPins $runtimeBinPaths)
        $runtimeDependencyIntegrity = ((Get-JsonSha256 $runtimeDependencyPinsAfter) -eq $runtimeDependencyPinSha)
        if ($failureClass) { $resultStatus = $failureClass }
        elseif (-not $runtimeDependencyIntegrity) { $failureClass = 'RUNTIME_DEPENDENCY_CHANGED_DURING_RUN'; $resultStatus = 'RUNNER_FAILED' }
        elseif ($engineExitCode -ne 0 -or -not $engineSha -or $engineReceiptStatus -ne 'DIAGNOSTIC_COMPLETE') {
            $resultStatus = 'RUNNER_FAILED'
            if ($engineReceiptStatus -eq 'FAIL') {
                try {
                    $engineObject = Get-Content -LiteralPath $outputPath -Raw | ConvertFrom-Json -ErrorAction Stop
                    if ([string]$engineObject.error -match 'depends on "([A-Za-z0-9_.-]+\.dll)" which is missing') { $failureClass = 'MISSING_RUNTIME_DEPENDENCY:' + $Matches[1] }
                    else { $failureClass = 'ENGINE_REPORTED_FAIL' }
                } catch { $failureClass = 'ENGINE_FAILURE_RECEIPT_PARSE_ERROR' }
            } elseif ($engineReceiptStatus -eq 'UNPARSEABLE') { $failureClass = 'ENGINE_RECEIPT_UNPARSEABLE' }
            else { $failureClass = 'ENGINE_EXIT_OR_STATUS_MISMATCH' }
        }
        else { $resultStatus = 'DIAGNOSTIC_COMPLETE' }
    } catch {
        $resultStatus = 'RUNNER_LAUNCH_FAILED'
        $failureClass = $_.Exception.GetType().FullName
    } finally {
        $proc.Dispose()
    }
}

$resource = [ordered]@{
    schema = 'phoenix_forge_enoch_f01_mismatch_diagnostic_resource_v01'
    run_id = $RunId
    observed_local = [DateTimeOffset]::Now.ToString('o')
    status = $resultStatus
    preflight_device_not_idle = (-not $isQuiet)
    gpu = [ordered]@{ name = $gpuModel; idle_threshold_percent = 5; minimum_free_gpu_memory_mib = $MinimumFreeGpuMemoryMiB; preflight_samples = $snapshots; system_wide_utilization_peak_during_inference = $maxGpuUtil; peak_memory_used_mib_during_run = $peakGpuMemory; utilization_is_not_a_benchmark_claim = $true }
    system = [ordered]@{ free_ram_at_run_start_bytes = $freeAtStart; minimum_free_ram_bytes = $minimumFreeBytes; minimum_free_gpu_memory_bytes = $minimumFreeGpuBytes; peak_runner_working_set_bytes = $peakWorkingSet; power_plan = $power }
    runner = [ordered]@{ sha256 = $pins.runner_sha256; controller_sha256 = $controllerSha; exit_code = $engineExitCode; engine_receipt_status = $engineReceiptStatus; output_receipt = if ($engineSha) { [IO.Path]::GetFileName($outputPath) } else { $null }; output_receipt_sha256 = $engineSha; failure_class = $failureClass }
    runtime_dependencies = [ordered]@{ pin_count = $runtimeDependencyPins.Count; pins_sha256_before = $runtimeDependencyPinSha; pins_sha256_after = if ($runtimeDependencyPinsAfter) { Get-JsonSha256 $runtimeDependencyPinsAfter } else { $null }; unchanged_during_run = $runtimeDependencyIntegrity; pins_after = $runtimeDependencyPinsAfter; controller_binding_receipt = [IO.Path]::GetFileName($bindingPath) }
    retention = [ordered]@{ parsed_data_saved = $false; raw_logs_saved = $false; output_receipt_contains_metadata_only = ($null -ne $engineSha) }
}
Write-NewJson $resourcePath $resource
Write-Output ("{0}: {1}; resource receipt: {2}" -f $RunId, $resultStatus, $resourcePath)
