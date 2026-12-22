param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\wavefront-ocellus\a001'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$cliExe = Join-Path $TargetRoot 'wavefront_ocellus.exe'
if (-not (Test-Path -LiteralPath $cliExe)) { throw "Missing CLI executable: $cliExe" }

function Sample-HostCpuPercent([int]$Seconds = 5) {
    $samples = Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples $Seconds
    $sum = 0.0
    $cnt = 0
    foreach ($cs in $samples.CounterSamples) {
        $sum += [double]$cs.CookedValue
        $cnt += 1
    }
    if ($cnt -eq 0) { return 100.0 }
    return [Math]::Round(($sum / $cnt), 3)
}

$preChecks = [System.Collections.Generic.List[double]]::new()
$quietOk = $false
for ($attempt = 0; $attempt -le 5; $attempt++) {
    $cpu = Sample-HostCpuPercent -Seconds 5
    $preChecks.Add($cpu)
    Write-Output "A001 WO-G6 quiet precheck $($attempt+1)/6: ${cpu}% host CPU (limit <= 15.0%)"
    if ($cpu -le 15.0) { $quietOk = $true; break }
    if ($attempt -lt 5) { Start-Sleep -Seconds 15 }
}

$econPath = Join-Path $TargetRoot 'WAVEFRONT-OCELLUS-A001-ECONOMICS-RECEIPT.json'
if (-not $quietOk) {
    $blocked = [ordered]@{
        schema = 'WAVEFRONT-OCELLUS-A001-ECONOMICS-RECEIPT-V01'
        campaign = 'ginger-kitsune-odin-lab-v01'
        attempt = 'wavefront-ocellus-a001'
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
    Write-Output 'A001 WO-G6 QUIET_HOST_BLOCKED'
    exit 0
}

$matrix = @(
    @{ label = 'K50_R0';  n_keys = 50000;  radius = 0; iters = 64; order = @('flat_slab', 'wavefront_art') },
    @{ label = 'K50_R1';  n_keys = 50000;  radius = 1; iters = 64; order = @('wavefront_art', 'flat_slab') },
    @{ label = 'K50_R2';  n_keys = 50000;  radius = 2; iters = 64; order = @('flat_slab', 'wavefront_art') },
    @{ label = 'K100_R0'; n_keys = 100000; radius = 0; iters = 64; order = @('wavefront_art', 'flat_slab') },
    @{ label = 'K100_R1'; n_keys = 100000; radius = 1; iters = 64; order = @('flat_slab', 'wavefront_art') },
    @{ label = 'K100_R2'; n_keys = 100000; radius = 2; iters = 64; order = @('wavefront_art', 'flat_slab') },
    @{ label = 'K200_R0'; n_keys = 200000; radius = 0; iters = 64; order = @('flat_slab', 'wavefront_art') },
    @{ label = 'K200_R1'; n_keys = 200000; radius = 1; iters = 64; order = @('wavefront_art', 'flat_slab') },
    @{ label = 'K200_R2'; n_keys = 200000; radius = 2; iters = 64; order = @('flat_slab', 'wavefront_art') },
    @{ label = 'K50_OPS';  n_keys = 50000;  radius = 0; iters = 64; order = @('prefix', 'range', 'diff') },
    @{ label = 'K100_OPS'; n_keys = 100000; radius = 0; iters = 64; order = @('range', 'diff', 'prefix') },
    @{ label = 'K200_OPS'; n_keys = 200000; radius = 0; iters = 64; order = @('diff', 'prefix', 'range') }
)

$cells = [System.Collections.Generic.List[object]]::new()
foreach ($cfg in $matrix) {
    foreach ($mode in $cfg.order) {
        $raw = & $cliExe '--bench' $mode "$($cfg.n_keys)" "$($cfg.radius)" "$($cfg.iters)"
        if ($LASTEXITCODE -ne 0) { throw "Bench $mode $($cfg.label) failed ($LASTEXITCODE)" }
        $parsed = $raw | ConvertFrom-Json
        $cells.Add([ordered]@{
            workload = $cfg.label
            mode = $parsed.mode
            n_keys = $parsed.n_keys
            radius = $parsed.radius
            iters = $parsed.iters
            p50_us = $parsed.p50_us
            p95_us = $parsed.p95_us
            p99_us = $parsed.p99_us
            matches_mean = $parsed.matches_mean
            probe_cost_mean = $parsed.probe_cost_mean
            skipped_subtrees_mean = $parsed.skipped_subtrees_mean
            sink = $parsed.sink
        })
        Write-Output "CELL $($cfg.label) $mode | p50=$($parsed.p50_us) us | p95=$($parsed.p95_us) us | cost=$($parsed.probe_cost_mean) | matches=$($parsed.matches_mean)"
    }
}

$postCpu = Sample-HostCpuPercent -Seconds 5
$receipt = [ordered]@{
    schema = 'WAVEFRONT-OCELLUS-A001-ECONOMICS-RECEIPT-V01'
    campaign = 'ginger-kitsune-odin-lab-v01'
    attempt = 'wavefront-ocellus-a001'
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
    population = 'synthetic 12-scalar ASCII keys with natural prefix clustering, n_keys in {50k, 100k, 200k}, radii {0, 1, 2}, warm RAM'
    cells = @($cells)
}
[System.IO.File]::WriteAllText($econPath, ((ConvertTo-Json -InputObject $receipt -Depth 8) + "`n"), [System.Text.UTF8Encoding]::new($false))
Write-Output "A001 WO-G6 DONE | status=$($receipt.status) | postCpu=${postCpu}%"
