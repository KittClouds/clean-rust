param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\horizon-ocellus\a001'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$cliExe = Join-Path $TargetRoot 'horizon_ocellus.exe'
if (-not (Test-Path -LiteralPath $cliExe)) { throw "Missing CLI executable: $cliExe" }

function Sample-HostCpuPercent([int]$Seconds = 5) {
    $samples = Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples $Seconds
    $vals = $samples.CounterSamples | ForEach-Object { [double]$_.CookedValue }
    $sum = 0.0; $cnt = 0
    foreach ($v in $vals) { $sum += $v; $cnt += 1 }
    if ($cnt -eq 0) { return 100.0 }
    return [Math]::Round(($sum / $cnt), 3)
}

$preChecks = [System.Collections.Generic.List[double]]::new()
$quietOk = $false
for ($attempt = 0; $attempt -le 5; $attempt++) {
    $cpu = Sample-HostCpuPercent -Seconds 5
    $preChecks.Add($cpu)
    Write-Output "HO-G6 quiet precheck $($attempt+1)/6: ${cpu}% host CPU (limit <= 15.0%)"
    if ($cpu -le 15.0) { $quietOk = $true; break }
    if ($attempt -lt 5) { Start-Sleep -Seconds 15 }
}

$econPath = Join-Path $TargetRoot 'HORIZON-OCELLUS-A001-ECONOMICS-RECEIPT.json'
if (-not $quietOk) {
    $blocked = [ordered]@{
        schema = 'HORIZON-OCELLUS-A001-ECONOMICS-RECEIPT-V01'
        campaign = 'ginger-kitsune-odin-lab-v01'
        attempt = 'horizon-ocellus-a001'
        status = 'QUIET_HOST_BLOCKED'
        authority = 'proposed'
        qualification = 'HOLD'
        quiet_gate = [ordered]@{
            precheck_limit_percent = 15.0
            precheck_seconds = 5
            retries = 5
            retry_wait_seconds = 15
            precheck_cpu_percent = @($preChecks)
        }
        cells = @()
        note = 'Quiet-host threshold <= 15.0% host CPU was not met; zero timing cells ran.'
    }
    [System.IO.File]::WriteAllText($econPath, ((ConvertTo-Json -InputObject $blocked -Depth 8) + "`n"), [System.Text.UTF8Encoding]::new($false))
    Write-Output 'HO-G6 QUIET_HOST_BLOCKED'
    exit 0
}

$modes = @('SAT_DOUBLE', 'LADDER_BINSEARCH', 'BETA_EVEN_TAIL', 'OOD_SIMD_VEC', 'OOD_JOINT_GATE')
$iters = 400
$cells = [System.Collections.Generic.List[object]]::new()
foreach ($mode in $modes) {
    $raw = & $cliExe '--bench' $mode "$iters"
    if ($LASTEXITCODE -ne 0) { throw "Bench $mode failed" }
    $parsed = $raw | ConvertFrom-Json
    $cells.Add([ordered]@{
        mode = $parsed.mode
        iters = $parsed.iters
        ops_per_iter = $parsed.ops_per_iter
        p50_ns = $parsed.p50_ns
        p95_ns = $parsed.p95_ns
        p99_ns = $parsed.p99_ns
        sink = $parsed.sink
    })
    Write-Output "CELL $mode | p50=$($parsed.p50_ns) ns | p95=$($parsed.p95_ns) ns | p99=$($parsed.p99_ns) ns"
}

$postCpu = Sample-HostCpuPercent -Seconds 5
$receipt = [ordered]@{
    schema = 'HORIZON-OCELLUS-A001-ECONOMICS-RECEIPT-V01'
    campaign = 'ginger-kitsune-odin-lab-v01'
    attempt = 'horizon-ocellus-a001'
    status = if ($postCpu -gt 20.0) { 'POSTCHECK_CONTAMINATED' } else { 'MEASURED_QUIET_HOST' }
    authority = 'proposed'
    qualification = 'HOLD'
    quiet_gate = [ordered]@{
        precheck_limit_percent = 15.0
        precheck_seconds = 5
        precheck_cpu_percent = @($preChecks)
        postcheck_cpu_percent = $postCpu
        postcheck_contaminated_above_percent = 20.0
    }
    population = 'warm RAM, 400 iters x 256 ops per mode, bounds checks ON'
    cells = @($cells)
}
[System.IO.File]::WriteAllText($econPath, ((ConvertTo-Json -InputObject $receipt -Depth 8) + "`n"), [System.Text.UTF8Encoding]::new($false))
Write-Output "HO-G6 DONE | status=$($receipt.status) | postCpu=${postCpu}%"
