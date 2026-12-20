param(
    [string]$RunDir = 'C:\orraea-odin-target\orraea-eyes\e2\e2-a001\seal-01',
    [string]$SlabPath = 'D:\orraea-eyes-cold-slabs\e2\e2-cold-slab-16m.bin'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToUpperInvariant()
}

$ExePath = Join-Path $RunDir 'e2-economics.exe'
$ReceiptPath = Join-Path $RunDir 'E2-ECONOMICS-RECEIPT.json'
$LogRoot = Join-Path $RunDir 'economics-cells'
if (-not (Test-Path -LiteralPath $ExePath)) { throw "E2 economics executable missing: $ExePath" }
if (-not (Test-Path -LiteralPath $SlabPath)) { throw "Cold slab missing: $SlabPath" }
if (Test-Path -LiteralPath $ReceiptPath) { throw "Economics receipt already exists; use a new run identity: $ReceiptPath" }
New-Item -ItemType Directory -Force -Path $LogRoot | Out-Null

function Get-CpuWindow {
    $samples = @(Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples 5)
    $values = @($samples | ForEach-Object { [double]$_.CounterSamples[0].CookedValue })
    $sum = 0.0
    foreach ($value in $values) { $sum += $value }
    return [Math]::Round($sum / $values.Count, 3)
}

function Quote-Argument([string]$Value) { '"' + $Value.Replace('"','\"') + '"' }

function Invoke-Cell([int]$Pair, [string]$Mode, [int]$Ordinal) {
    $prechecks = [System.Collections.Generic.List[double]]::new()
    $quiet = $false
    for ($attempt = 0; $attempt -le 5; $attempt++) {
        $cpu = Get-CpuWindow
        $prechecks.Add($cpu)
        if ($cpu -le 15.0) { $quiet = $true; break }
        if ($attempt -lt 5) { Start-Sleep -Seconds 15 }
    }
    if (-not $quiet) {
        return [ordered]@{
            pair = $Pair; ordinal = $Ordinal; mode = $Mode; status = 'QUIET_HOST_BLOCKED'
            precheck_cpu_percent = @($prechecks); postcheck_cpu_percent = $null
            cpu_seconds = 0.0; wall_seconds = 0.0; peak_rss_bytes_sampled = 0
            parsed_result = $null; exit_code = $null
            output = $null; stdout = $null; stderr = $null
        }
    }

    $output = Join-Path $LogRoot ("pair-{0:D2}-{1}-{2:D2}.tsv" -f $Pair,$Mode,$Ordinal)
    $stdout = Join-Path $LogRoot ("pair-{0:D2}-{1}-{2:D2}.stdout.txt" -f $Pair,$Mode,$Ordinal)
    $stderr = Join-Path $LogRoot ("pair-{0:D2}-{1}-{2:D2}.stderr.txt" -f $Pair,$Mode,$Ordinal)
    $arguments = @('--run',$Mode,$SlabPath,$output)
    $quoted = ($arguments | ForEach-Object { Quote-Argument $_ }) -join ' '
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $proc = Start-Process -FilePath $ExePath -ArgumentList $quoted -WorkingDirectory (Split-Path -Parent $ExePath) `
        -NoNewWindow -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $peakRss = 0L
    while (-not $proc.HasExited) {
        try {
            $sample = Get-Process -Id $proc.Id -ErrorAction Stop
            if ($sample.WorkingSet64 -gt $peakRss) { $peakRss = [long]$sample.WorkingSet64 }
        } catch { }
        Start-Sleep -Milliseconds 10
        $proc.Refresh()
    }
    $proc.WaitForExit()
    $clock.Stop()
    $proc.Refresh()
    $postCpu = Get-CpuWindow
    $cellStatus = if ($proc.ExitCode -ne 0) { 'FAILED' } elseif ($postCpu -gt 20.0) { 'CONTAMINATED' } else { 'PASS' }
    $row = $null
    if (Test-Path -LiteralPath $output) {
        $parts = (Get-Content -Raw -LiteralPath $output).Trim().Split("`t")
        if ($parts.Count -eq 12 -and $parts[0] -eq 'E2ECONOMICS') {
            $row = [ordered]@{
                mode = $parts[1]; queries = [int]$parts[2]
                screen_ns = [long]$parts[3]; subspace_ns = [long]$parts[4]
                coalescing_ns = [long]$parts[5]; io_ns = [long]$parts[6]
                blake3_ns = [long]$parts[7]; total_ns = [long]$parts[8]
                direct_file_bytes = [long]$parts[9]; checksum = [long]$parts[10]
                digest_accumulator = [long]$parts[11]
            }
        }
    }
    return [ordered]@{
        pair = $Pair; ordinal = $Ordinal; mode = $Mode; status = $cellStatus
        precheck_cpu_percent = @($prechecks); postcheck_cpu_percent = $postCpu
        exit_code = $proc.ExitCode; cpu_seconds = [Math]::Round($proc.TotalProcessorTime.TotalSeconds,6)
        wall_seconds = [Math]::Round($clock.Elapsed.TotalSeconds,6)
        peak_rss_bytes_sampled = $peakRss; parsed_result = $row
        output = $output; stdout = $stdout; stderr = $stderr
    }
}

$schedule = @(
    @{ pair = 1; modes = @('warm','cold') },
    @{ pair = 2; modes = @('cold','warm') },
    @{ pair = 3; modes = @('warm','cold') }
)
$cells = [System.Collections.Generic.List[object]]::new()
$ordinal = 0
foreach ($pair in $schedule) {
    foreach ($mode in $pair.modes) {
        $ordinal += 1
        $cell = Invoke-Cell ([int]$pair.pair) $mode $ordinal
        $cells.Add($cell)
        if ($cell['status'] -eq 'QUIET_HOST_BLOCKED') { break }
        if ($cell['status'] -eq 'FAILED') { break }
    }
    if (@($cells | Where-Object { $_['status'] -eq 'QUIET_HOST_BLOCKED' -or $_['status'] -eq 'FAILED' }).Count -gt 0) { break }
}

$status = 'PASS'
if (@($cells | Where-Object { $_['status'] -eq 'QUIET_HOST_BLOCKED' }).Count -gt 0) { $status = 'QUIET_HOST_BLOCKED' }
elseif (@($cells | Where-Object { $_['status'] -eq 'FAILED' }).Count -gt 0) { $status = 'FAILED' }
elseif (@($cells | Where-Object { $_['status'] -eq 'CONTAMINATED' }).Count -gt 0) { $status = 'CONTAMINATED' }
elseif ($cells.Count -ne 6) { $status = 'INCOMPLETE' }

$validRows = @($cells | Where-Object { $_['parsed_result'] -ne $null })
$modeSummary = [ordered]@{}
foreach ($mode in @('warm','cold')) {
    $rows = @($validRows | Where-Object { $_['mode'] -eq $mode } | ForEach-Object { $_['parsed_result'] })
    if ($rows.Count -gt 0) {
        $means = [ordered]@{}
        foreach ($field in @('screen_ns','subspace_ns','coalescing_ns','io_ns','blake3_ns','total_ns')) {
            $sum = 0.0
            foreach ($row in $rows) { $sum += [double]$row[$field] }
            $means[$field + '_mean'] = [Math]::Round($sum / $rows.Count,3)
        }
        $totalNs = 0.0
        foreach ($row in $rows) { $totalNs += [double]$row['total_ns'] }
        $means['mean_ms_per_query'] = [Math]::Round(($totalNs / $rows.Count) / 1e6 / 128,6)
        $modeSummary[$mode] = $means
    }
}
$paired = @()
foreach ($pairId in 1..3) {
    $warm = @($validRows | Where-Object { $_['pair'] -eq $pairId -and $_['mode'] -eq 'warm' } | Select-Object -First 1)
    $cold = @($validRows | Where-Object { $_['pair'] -eq $pairId -and $_['mode'] -eq 'cold' } | Select-Object -First 1)
    if ($warm.Count -eq 1 -and $cold.Count -eq 1) {
        $paired += [ordered]@{ pair = $pairId; cold_minus_warm_total_ns = [long]($cold[0]['parsed_result'].total_ns - $warm[0]['parsed_result'].total_ns) }
    }
}

$totalCpu = 0.0
$totalWall = 0.0
foreach ($cell in $cells) {
    $totalCpu += [double]$cell['cpu_seconds']
    $totalWall += [double]$cell['wall_seconds']
}

$receipt = [ordered]@{
    schema = 'ORRAEA-EYES-E2-ECONOMICS-RECEIPT-V01'
    campaign = 'ginger-kitsune-odin-lab-v01'; attempt = 'orraea-eyes-e2-a001'
    status = $status; authority = 'proposed'; qualification = 'HOLD'
    primary_measure = 'paired end-to-end benchmark wall time per query; stage timings also reported'
    workload = [ordered]@{ slab_path = $SlabPath; slab_bytes = (Get-Item -LiteralPath $SlabPath).Length; query_count_per_process = 128; pages_per_query = 16; page_bytes = 4096; direct_reads_use_file_flag_no_buffering = $true; mmap = $false }
    quiet_gate = [ordered]@{ precheck_limit_percent = 15.0; precheck_seconds = 5; retries = 5; retry_wait_seconds = 15; postcheck_seconds = 5; postcheck_contaminated_above_percent = 20.0 }
    runner_sha256 = Get-Sha256 $PSCommandPath
    executable_sha256 = Get-Sha256 $ExePath
    interleave_schedule = @('warm,cold','cold,warm','warm,cold')
    cells = @($cells); paired_differences = $paired; by_mode = $modeSummary
    total_benchmark_cpu_seconds = [Math]::Round($totalCpu,6)
    total_benchmark_wall_seconds = [Math]::Round($totalWall,6)
    cold_slab_sha256 = (Get-FileHash -LiteralPath $SlabPath -Algorithm SHA256).Hash.ToUpperInvariant()
    note = 'Mechanism microbenchmark only; not an integrated retrieval result. No observer or external model contact.'
}
$json = ConvertTo-Json -InputObject $receipt -Depth 12
[System.IO.File]::WriteAllText($ReceiptPath,$json + "`n",[System.Text.UTF8Encoding]::new($false))
$digest = (Get-FileHash -LiteralPath $ReceiptPath -Algorithm SHA256).Hash.ToUpperInvariant()
[System.IO.File]::WriteAllText($ReceiptPath + '.sha256',($digest + '  E2-ECONOMICS-RECEIPT.json' + "`n"),[System.Text.UTF8Encoding]::new($false))
Write-Output "E2 economics status: $status; SHA256: $digest"
