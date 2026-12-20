param(
    [ValidateRange(3, 9)]
    [int]$Repetitions = 5,
    [string]$TraceExe = 'C:\orraea-odin-target\kitsune-trace-bench.exe'
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path -LiteralPath $TraceExe)) {
    throw "Missing executable: $TraceExe"
}

$fi = Get-Item -LiteralPath $TraceExe
$binHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $TraceExe).Hash.ToLowerInvariant()
$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$runDir = Join-Path $project "results\phase-c-$stamp"
New-Item -ItemType Directory -Path $runDir -Force | Out-Null

$scenarios = @('fnf_normalize_100k', 'trace_collapse_k8', 'pomset_rope_5k', 'trace_lens_roundtrip_10k')
$samples = [System.Collections.Generic.List[object]]::new()

function Get-Median([double[]]$Values) {
    $sorted = $Values | Sort-Object
    $n = $sorted.Count
    if ($n % 2 -eq 1) { return [double]$sorted[($n - 1) / 2] }
    return ([double]$sorted[$n / 2 - 1] + [double]$sorted[$n / 2]) / 2.0
}

for ($rep = 0; $rep -lt $Repetitions; $rep++) {
    $rot = @()
    for ($i = 0; $i -lt $scenarios.Count; $i++) {
        $rot += $scenarios[($i + $rep) % $scenarios.Count]
    }
    foreach ($scn in $rot) {
        $psi = [System.Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $TraceExe
        $psi.Arguments = $scn
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $proc = [System.Diagnostics.Process]::new()
        $proc.StartInfo = $psi
        if (-not $proc.Start()) { throw "Failed to start $TraceExe $scn" }
        $peak = 0L
        while (-not $proc.HasExited) {
            $proc.Refresh()
            try { $pw = [int64]$proc.PeakWorkingSet64; if ($pw -gt $peak) { $peak = $pw } } catch {}
            Start-Sleep -Milliseconds 1
        }
        $stdout = $proc.StandardOutput.ReadToEnd().Trim()
        $proc.WaitForExit()
        $proc.Refresh()
        try { $pw = [int64]$proc.PeakWorkingSet64; if ($pw -gt $peak) { $peak = $pw } } catch {}
        if ($proc.ExitCode -ne 0) { throw "$scn failed: $stdout" }

        $fields = @{}
        foreach ($m in [regex]::Matches($stdout, '([A-Za-z0-9_]+)=([^\s]+)')) {
            $fields[$m.Groups[1].Value] = $m.Groups[2].Value
        }
        $obj = [ordered]@{
            scenario       = $scn
            repetition     = $rep
            elapsed_ns     = [int64]$fields.elapsed_ns
            checksum       = [uint64]$fields.checksum
            peak_rss_bytes = $peak
            stdout         = $stdout
        }
        foreach ($extra in @('layers', 'naive_ns', 'lazy_ns', 'naive_states', 'lazy_states', 'scratch_one_ns', 'recomputed_nodes', 'sibling_recomputed')) {
            if ($fields.ContainsKey($extra)) {
                $obj[$extra] = [int64]$fields[$extra]
            }
        }
        $samples.Add([pscustomobject]$obj)
    }
    Write-Host "  Phase C rep $($rep + 1)/$Repetitions complete"
}

$summary = [ordered]@{}
foreach ($scn in $scenarios) {
    $rows = @($samples | Where-Object { $_.scenario -eq $scn })
    $ms = @($rows | ForEach-Object { [double]$_.elapsed_ns / 1e6 })
    $rss = @($rows | ForEach-Object { [double]$_.peak_rss_bytes / 1048576.0 })
    $entry = [ordered]@{
        median_ms      = [math]::Round((Get-Median $ms), 4)
        min_ms         = [math]::Round((($ms | Measure-Object -Minimum).Minimum), 4)
        max_ms         = [math]::Round((($ms | Measure-Object -Maximum).Maximum), 4)
        median_rss_mib = [math]::Round((Get-Median $rss), 2)
        checksum       = $rows[0].checksum
    }
    foreach ($extra in @('layers', 'naive_states', 'lazy_states', 'recomputed_nodes', 'sibling_recomputed')) {
        if ($rows[0].PSObject.Properties[$extra]) {
            $entry[$extra] = $rows[0].$extra
        }
    }
    if ($rows[0].PSObject.Properties['naive_ns']) {
        $entry['naive_median_ms'] = [math]::Round((Get-Median @($rows | ForEach-Object { [double]$_.naive_ns / 1e6 })), 4)
        $entry['lazy_median_ms'] = [math]::Round((Get-Median @($rows | ForEach-Object { [double]$_.lazy_ns / 1e6 })), 4)
    }
    if ($rows[0].PSObject.Properties['scratch_one_ns']) {
        $entry['scratch_one_median_ms'] = [math]::Round((Get-Median @($rows | ForEach-Object { [double]$_.scratch_one_ns / 1e6 })), 4)
    }
    $summary[$scn] = $entry
}

$receipt = [ordered]@{
    schema                 = 'kitsune-trace-phase-c-v1'
    generated_utc          = $stamp
    odin_version           = (& 'C:\Tools\Odin\dev-2026-12\odin.exe' version | Out-String).Trim()
    repetitions            = $Repetitions
    bounds_checks_disabled = $false
    binary                 = [ordered]@{
        path       = $TraceExe
        size_bytes = [int64]$fi.Length
        sha256     = $binHash
    }
    summary                = $summary
    samples                = $samples
}

$rpath = Join-Path $runDir 'PHASE-C-RECEIPT.json'
$receipt | ConvertTo-Json -Depth 6 | Set-Content -Path $rpath -Encoding UTF8
$rhash = (Get-FileHash -Algorithm SHA256 -LiteralPath $rpath).Hash.ToLowerInvariant()
"$rhash  PHASE-C-RECEIPT.json" | Set-Content -Path (Join-Path $runDir 'PHASE-C-RECEIPT.sha256') -Encoding ASCII
Write-Host "Phase C Receipt: $rpath"
Write-Host "Phase C SHA-256: $rhash"
