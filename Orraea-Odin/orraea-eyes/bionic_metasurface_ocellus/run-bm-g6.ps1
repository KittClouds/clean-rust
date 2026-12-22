param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\bionic-metasurface-ocellus\a001'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$cliExe = Join-Path $TargetRoot 'bionic_metasurface_ocellus.exe'
if (-not (Test-Path -LiteralPath $cliExe)) { throw "Missing CLI executable: $cliExe" }

function Sample-HostCpuPercent([int]$Seconds = 5) {
    $samples = Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples $Seconds
    $vals = $samples.CounterSamples | ForEach-Object { [double]$_.CookedValue }
    return [Math]::Round((($vals | Measure-Object -Average).Average), 3)
}

$preChecks = [System.Collections.Generic.List[double]]::new()
$quietOk = $false
for ($attempt = 0; $attempt -le 5; $attempt++) {
    $cpu = Sample-HostCpuPercent -Seconds 5
    $preChecks.Add($cpu)
    Write-Output "BM-G6 quiet precheck $($attempt+1)/6: ${cpu}% host CPU (limit <= 15.0%)"
    if ($cpu -le 15.0) { $quietOk = $true; break }
    if ($attempt -lt 5) { Start-Sleep -Seconds 15 }
}

$econPath = Join-Path $TargetRoot 'BIONIC-METASURFACE-OCELLUS-A001-ECONOMICS-RECEIPT.json'
if (-not $quietOk) {
    $blocked = [ordered]@{
        schema = 'BIONIC-METASURFACE-OCELLUS-A001-ECONOMICS-RECEIPT-V01'
        campaign = 'ginger-kitsune-odin-lab-v01'
        attempt = 'bionic-metasurface-ocellus-a001'
        status = 'QUIET_HOST_BLOCKED'
        authority = 'proposed'
        qualification = 'HOLD'
        quiet_gate = [ordered]@{
            precheck_limit_percent = 15.0; precheck_seconds = 5; retries = 5; retry_wait_seconds = 15
            precheck_cpu_percent = @($preChecks)
        }
        cells = @()
        note = 'Quiet-host threshold <= 15.0% host CPU was not met; zero timing cells ran.'
    }
    [System.IO.File]::WriteAllText($econPath, ((ConvertTo-Json -InputObject $blocked -Depth 8) + "`n"), [System.Text.UTF8Encoding]::new($false))
    Write-Output 'BM-G6 QUIET_HOST_BLOCKED'
    exit 0
}

$cells = [System.Collections.Generic.List[object]]::new()
$modes = @('APERTURE_COMPILE', 'TERNARY_DOT_SCALAR', 'TERNARY_DOT_SIMD4', 'BAREISS_H16', 'RUMP_DECONV')
foreach ($mode in $modes) {
    $raw = & $cliExe '--bench' $mode '400'
    if ($LASTEXITCODE -ne 0) { throw "Bench $mode failed" }
    $p = $raw | ConvertFrom-Json
    $cells.Add([ordered]@{ mode = $p.mode; iters = $p.iters; ops_per_iter = $p.ops_per_iter; p50_us = $p.p50_us; p95_us = $p.p95_us; p99_us = $p.p99_us; sink = $p.sink })
    Write-Output "CELL $mode | p50=$($p.p50_us) us | p95=$($p.p95_us) us"
}
$postCpu = Sample-HostCpuPercent -Seconds 5
$receipt = [ordered]@{
    schema = 'BIONIC-METASURFACE-OCELLUS-A001-ECONOMICS-RECEIPT-V01'
    campaign = 'ginger-kitsune-odin-lab-v01'
    attempt = 'bionic-metasurface-ocellus-a001'
    status = if ($postCpu -gt 20.0) { 'POSTCHECK_CONTAMINATED' } else { 'MEASURED_QUIET_HOST' }
    authority = 'proposed'
    qualification = 'HOLD'
    quiet_gate = [ordered]@{ precheck_limit_percent = 15.0; precheck_seconds = 5; precheck_cpu_percent = @($preChecks); postcheck_cpu_percent = $postCpu; postcheck_contaminated_above_percent = 20.0 }
    cells = @($cells)
}
[System.IO.File]::WriteAllText($econPath, ((ConvertTo-Json -InputObject $receipt -Depth 8) + "`n"), [System.Text.UTF8Encoding]::new($false))
Write-Output "BM-G6 DONE | status=$($receipt.status) | postCpu=${postCpu}%"
