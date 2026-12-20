param(
    [int]$Reps = 5
)

$ErrorActionPreference = "Stop"
$OdinExe   = "C:\Tools\Odin\dev-2026-12\odin.exe"
$PkgDir    = "C:\code land\clean-rust\Orraea-Odin\pharos-graph"
$TargetDir = "C:\orraea-odin-target"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

$BenchExe = Join-Path $TargetDir "pharos-graph-bench.exe"
$OdinSrc  = Join-Path $PkgDir "src"

Write-Host "[1/3] Building Odin pharos-graph (-o:speed -microarch:native, bounds checks ON)..."
& $OdinExe build (Join-Path $PkgDir "bench") `
    "-collection:pharos_graph=$OdinSrc" `
    -o:speed -microarch:native -vet -vet-packages:pharos_graph "-out:$BenchExe"
if ($LASTEXITCODE -ne 0) { throw "Odin build failed" }

$BinHash = (Get-FileHash -Path $BenchExe -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "  Bench exe sha256: $BinHash"

Write-Host "[2/3] Running $Reps Foundry-scale (153k nodes / 2.62M edges) + R05-scale repetitions..."
$runs = @()
for ($rep = 1; $rep -le $Reps; $rep++) {
    $json = (& $BenchExe).Trim() | ConvertFrom-Json
    $runs += $json
    if ($json.live_nodes -ne 153194 -or $json.live_edges -ne 2619977) {
        throw "Unexpected live counts on rep ${rep}: $($json.live_nodes) / $($json.live_edges)"
    }
    Write-Host ("  Rep {0}: G1_cold={1:N2}ms | G2_patch12={2:N3}ms ({3} edges) | G3_save={4:N2}ms load={5:N2}ms ({6:N1} MiB) | G4_1k={7:N2}ms ({8:N2} us/q) | G5_r05={9:N2}ms" -f `
        $rep, $json.g1_cold_ms, $json.g2_patch_12_ms, $json.patch_edges, $json.g3_save_ms, $json.g3_load_ms, ($json.phgx_bytes / 1MB), $json.g4_1k_ms, $json.g4_us_per_query, $json.g5_r05_ms)
}

function Get-Median([double[]]$vals) {
    $sorted = $vals | Sort-Object
    $n = $sorted.Count
    if ($n % 2 -eq 1) { return [double]$sorted[[int](($n - 1) / 2)] }
    return ([double]$sorted[($n / 2) - 1] + [double]$sorted[$n / 2]) / 2.0
}

$med = [ordered]@{
    g1_cold_build_153k_2_6m_ms       = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.g1_cold_ms })), 3)
    g2_patch_12_files_incremental_ms = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.g2_patch_12_ms })), 3)
    g3_phgx_save_ms                  = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.g3_save_ms })), 3)
    g3_phgx_load_ms                  = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.g3_load_ms })), 3)
    g3_phgx_total_ms                 = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.g3_total_ms })), 3)
    g4_traversal_suite_1k_ms         = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.g4_1k_ms })), 3)
    g4_us_per_query                  = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.g4_us_per_query })), 3)
    g5_narrative_r05_full_15_ms      = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.g5_r05_ms })), 3)
}

# Foundry reported Rust reference: 87,746 ms cold rebuild / 12-file JSON invalidation cliff
$med["speedup_cold_vs_foundry_87746ms"]  = [math]::Round(87746.0 / $med.g1_cold_build_153k_2_6m_ms, 1)
$med["speedup_patch12_vs_foundry_87746ms"] = [math]::Round(87746.0 / $med.g2_patch_12_files_incremental_ms, 1)

$receipt = [ordered]@{
    schema          = "orraea-odin-pharos-graph-bakeoff-v1"
    generated_utc   = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    odin_compiler   = (& $OdinExe version).Trim()
    odin_flags      = "-o:speed -microarch:native -vet -vet-packages:pharos_graph (bounds checks ON)"
    reps            = $Reps
    bench_bin_sha256 = $BinHash
    foundry_scale   = [ordered]@{
        live_nodes  = $runs[0].live_nodes
        live_edges  = $runs[0].live_edges
        phgx_bytes  = $runs[0].phgx_bytes
        patch_edges = $runs[0].patch_edges
        r05_nodes   = $runs[0].r05_nodes
        r05_edges   = $runs[0].r05_edges
        r05_phgx_bytes = $runs[0].r05_phgx_bytes
    }
    medians = $med
    runs    = $runs
}

$receiptPath = Join-Path $PkgDir "GRAPH-BAKEOFF-RECEIPT.json"
$receipt | ConvertTo-Json -Depth 8 | Set-Content -Path $receiptPath -Encoding UTF8
$receiptHash = (Get-FileHash -Path $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$receiptHash  GRAPH-BAKEOFF-RECEIPT.json" | Set-Content -Path "$receiptPath.sha256" -Encoding ASCII

Write-Host "[3/3] Receipt written: $receiptPath (sha256: $receiptHash)"
foreach ($k in $med.Keys) {
    Write-Host ("  {0}: {1}" -f $k, $med[$k])
}
