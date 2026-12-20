param(
    [int]$Reps = 5
)

$ErrorActionPreference = "Stop"
$OdinExe   = "C:\Tools\Odin\dev-2026-12\odin.exe"
$PkgDir    = "C:\code land\clean-rust\Orraea-Odin\pharos-ingest"
$TargetDir = "C:\orraea-odin-target"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

$BenchExe = Join-Path $TargetDir "pharos-ingest-bench.exe"
$OdinSrc  = Join-Path $PkgDir "src"

Write-Host "[1/3] Building Odin pharos-ingest (-o:speed -microarch:native, bounds checks ON)..."
& $OdinExe build (Join-Path $PkgDir "bench") `
    "-collection:pharos_ingest=$OdinSrc" `
    "-collection:kitsune_origin_slp=C:\code land\clean-rust\Orraea-Odin\kitsune-origin-slp\src" `
    "-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src" `
    -o:speed -microarch:native -vet -vet-packages:pharos_ingest "-out:$BenchExe"
if ($LASTEXITCODE -ne 0) { throw "Odin build failed" }

$BinHash = (Get-FileHash -Path $BenchExe -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "  Bench exe sha256: $BinHash"

Write-Host "[2/3] Running $Reps end-to-end Living Pipeline (1,000 docs / 16 MiB / 200k lexicon / 32 rules) repetitions..."
$runs = @()
for ($rep = 1; $rep -le $Reps; $rep++) {
    $json = (& $BenchExe).Trim() | ConvertFrom-Json
    $runs += $json
    if ($json.i5_noop_allocs -ne 0 -or $json.i3_wakeups -ne 8) {
        throw "Invariant failed on rep ${rep}: noop_allocs=$($json.i5_noop_allocs) wakeups=$($json.i3_wakeups)"
    }
    Write-Host ("  Rep {0}: I1_cold={1:N2}ms | I2_inc12={2:N2}ms | I3_wake={3:N2}ms | I4_ws12={4:N2}ms | I5_noop={5:N3}ms (allocs={6})" -f `
        $rep, $json.i1_cold_ms, $json.i2_inc_ms, $json.i3_wakeup_ms, $json.i4_ws_ms, $json.i5_noop_ms, $json.i5_noop_allocs)
}

function Get-Median([double[]]$vals) {
    $sorted = $vals | Sort-Object
    $n = $sorted.Count
    if ($n % 2 -eq 1) { return [double]$sorted[[int](($n - 1) / 2)] }
    return ([double]$sorted[($n / 2) - 1] + [double]$sorted[$n / 2]) / 2.0
}

$med = [ordered]@{
    i1_cold_ingest_1k_docs_ms     = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.i1_cold_ms })), 3)
    i2_incremental_12_doc_edit_ms = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.i2_inc_ms })), 3)
    i3_alias_wakeup_1k_docs_ms    = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.i3_wakeup_ms })), 3)
    i4_whitespace_only_12_docs_ms = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.i4_ws_ms })), 3)
    i5_noop_steady_state_ms       = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.i5_noop_ms })), 3)
}
$med["speedup_inc12_vs_cold"] = [math]::Round($med.i1_cold_ingest_1k_docs_ms / $med.i2_incremental_12_doc_edit_ms, 1)

$receipt = [ordered]@{
    schema          = "orraea-odin-pharos-ingest-bakeoff-v1"
    generated_utc   = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    odin_compiler   = (& $OdinExe version).Trim()
    odin_flags      = "-o:speed -microarch:native -vet -vet-packages:pharos_ingest (bounds checks ON)"
    reps            = $Reps
    bench_bin_sha256 = $BinHash
    corpus          = [ordered]@{
        docs          = $runs[0].docs
        raw_bytes     = $runs[0].raw_bytes
        lexicon       = $runs[0].lexicon
        phgx_bytes    = $runs[0].phgx_bytes
        i2_untouched  = $runs[0].i2_untouched
        i3_wakeups    = $runs[0].i3_wakeups
        i5_noop_allocs = $runs[0].i5_noop_allocs
    }
    medians = $med
    runs    = $runs
}

$receiptPath = Join-Path $PkgDir "INGEST-BAKEOFF-RECEIPT.json"
$receipt | ConvertTo-Json -Depth 8 | Set-Content -Path $receiptPath -Encoding UTF8
$receiptHash = (Get-FileHash -Path $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$receiptHash  INGEST-BAKEOFF-RECEIPT.json" | Set-Content -Path "$receiptPath.sha256" -Encoding ASCII

Write-Host "[3/3] Receipt written: $receiptPath (sha256: $receiptHash)"
foreach ($k in $med.Keys) {
    Write-Host ("  {0}: {1}" -f $k, $med[$k])
}
