param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\folded-ocellus\a001'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$cliExe = Join-Path $TargetRoot 'folded_ocellus.exe'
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
    Write-Output "FO-G6 quiet precheck $($attempt+1)/6: ${cpu}% host CPU (limit <= 15.0%)"
    if ($cpu -le 15.0) {
        $quietOk = $true
        break
    }
    if ($attempt -lt 5) { Start-Sleep -Seconds 15 }
}

$econPath = Join-Path $TargetRoot 'FOLDED-OCELLUS-A001-ECONOMICS-RECEIPT.json'

if (-not $quietOk) {
    $blocked = [ordered]@{
        schema = 'FOLDED-OCELLUS-A001-ECONOMICS-RECEIPT-V01'
        campaign = 'ginger-kitsune-odin-lab-v01'
        attempt = 'folded-ocellus-a001'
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
        note = 'Quiet-host threshold <= 15.0% host CPU was not met across prechecks; zero timing cells ran. FO-G0..FO-G5 remain unaffected.'
    }
    [System.IO.File]::WriteAllText($econPath, ((ConvertTo-Json -InputObject $blocked -Depth 8) + "`n"), [System.Text.UTF8Encoding]::new($false))
    Write-Output "FO-G6 QUIET_HOST_BLOCKED"
    exit 0
}

# Run interleaved 3-arm shootout (E0, E3_640, E3_2SPEED) across DEV/SELECT/STRESS dims (n_vecs=865, iters=200)
$configs = @(
    @{ label = 'DEV_D32';     dim = 32;  n_vecs = 865; iters = 200; order = @('E0', 'E3_640', 'E3_2SPEED') },
    @{ label = 'SELECT_D128'; dim = 128; n_vecs = 865; iters = 200; order = @('E3_2SPEED', 'E0', 'E3_640') },
    @{ label = 'STRESS_D768'; dim = 768; n_vecs = 865; iters = 200; order = @('E3_640', 'E3_2SPEED', 'E0') }
)

$cells = [System.Collections.Generic.List[object]]::new()
foreach ($cfg in $configs) {
    foreach ($arm in $cfg.order) {
        $raw = & $cliExe '--bench' $arm "$($cfg.dim)" "$($cfg.n_vecs)" "$($cfg.iters)"
        if ($LASTEXITCODE -ne 0) { throw "Bench $arm $($cfg.label) failed" }
        $parsed = $raw | ConvertFrom-Json
        $cells.Add([ordered]@{
            workload = $cfg.label
            arm = $arm
            dim = $parsed.dim
            n_vecs = $parsed.n_vecs
            iters = $parsed.iters
            p50_us = $parsed.p50_us
            p95_us = $parsed.p95_us
            p99_us = $parsed.p99_us
            escalation_count = $parsed.escalation_count
            total_evals = $parsed.total_evals
            escalation_rate = $parsed.escalation_rate
            sink = $parsed.sink
        })
        Write-Output "CELL $($cfg.label) $arm | p50=$($parsed.p50_us) us | p95=$($parsed.p95_us) us | esc_rate=$($parsed.escalation_rate)"
    }
}
$postCpu = Sample-HostCpuPercent -Seconds 5
$contaminated = ($postCpu -gt 20.0)

$receipt = [ordered]@{
    schema = 'FOLDED-OCELLUS-A001-ECONOMICS-RECEIPT-V01'
    campaign = 'ginger-kitsune-odin-lab-v01'
    attempt = 'folded-ocellus-a001'
    status = if ($contaminated) { 'POSTCHECK_CONTAMINATED' } else { 'MEASURED_QUIET_HOST' }
    authority = 'proposed'
    qualification = 'HOLD'
    quiet_gate = [ordered]@{
        precheck_limit_percent = 15.0
        precheck_seconds = 5
        precheck_cpu_percent = @($preChecks)
        postcheck_cpu_percent = $postCpu
        postcheck_contaminated_above_percent = 20.0
    }
    population = 'well-conditioned unit-range synthetic vectors, n_vecs=865, iters=200 per cell, warm RAM'
    cells = @($cells)
}
[System.IO.File]::WriteAllText($econPath, ((ConvertTo-Json -InputObject $receipt -Depth 8) + "`n"), [System.Text.UTF8Encoding]::new($false))
Write-Output "FO-G6 DONE | status=$($receipt.status) | postCpu=${postCpu}%"
