param(
    [int]$Reps = 5
)

$ErrorActionPreference = "Stop"
$OdinExe   = "C:\Tools\Odin\dev-2026-12\odin.exe"
$PkgDir    = "C:\code land\clean-rust\Orraea-Odin\syve"
$TargetDir = "D:\orraea-odin-target"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

$OdinBenchExe = Join-Path $TargetDir "syve-bench.exe"
$RustTarget   = Join-Path $TargetDir "syve-rust-target"
$RustBenchExe = Join-Path $RustTarget "release\syve_rust_bench.exe"

$sourceRoots = @((Join-Path $PkgDir "src"), (Join-Path $PkgDir "bench"))
$sourceFiles = @(
    Get-ChildItem -LiteralPath $sourceRoots -Recurse -File -Filter "*.odin"
    Get-Item -LiteralPath (Join-Path $PkgDir "rust_bench\Cargo.toml")
    Get-Item -LiteralPath (Join-Path $PkgDir "rust_bench\Cargo.lock")
    Get-Item -LiteralPath (Join-Path $PkgDir "rust_bench\src\main.rs")
    Get-Item -LiteralPath $PSCommandPath
) | Sort-Object { $_.FullName.ToLowerInvariant() }
$sourceManifest = [ordered]@{
    schema = "orraea-odin-syve-source-manifest-v1"
    files = @($sourceFiles | ForEach-Object {
        $relativePath = $_.FullName.Substring($PkgDir.TrimEnd('\\').Length + 1).Replace('\\', '/')
        [ordered]@{
            path = $relativePath
            bytes = $_.Length
            sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    })
}
$sourceManifestPath = Join-Path $PkgDir "results\SYVE-SOURCE-MANIFEST-V01.json"
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $sourceManifestPath) | Out-Null
$sourceManifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $sourceManifestPath -Encoding UTF8
$sourceManifestHash = (Get-FileHash -LiteralPath $sourceManifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$sourceManifestHash  SYVE-SOURCE-MANIFEST-V01.json" | Set-Content -LiteralPath "$sourceManifestPath.sha256" -Encoding ASCII

Write-Host "[1/4] Building Odin Syve bench (-o:speed -microarch:native, bounds checks ON)..."
& $OdinExe build (Join-Path $PkgDir "bench") `
    -o:speed -microarch:native -vet -vet-packages:syve "-out:$OdinBenchExe"
if ($LASTEXITCODE -ne 0) { throw "Odin build failed" }

Write-Host "[2/4] Building isolated Rust GenesisV11 BM25F comparator (cargo release)..."
$env:CARGO_TARGET_DIR = $RustTarget
Push-Location (Join-Path $PkgDir "rust_bench")
try {
    & cargo build --release --quiet
    if ($LASTEXITCODE -ne 0) { throw "Rust cargo build failed" }
} finally {
    Pop-Location
}

$OdinHash = (Get-FileHash -Path $OdinBenchExe -Algorithm SHA256).Hash.ToLowerInvariant()
$RustHash = (Get-FileHash -Path $RustBenchExe -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "  Odin exe sha256: $OdinHash"
Write-Host "  Rust exe sha256: $RustHash"

Write-Host "[3/4] Running Gate K3 (4-regime quality shootout) + K3-Real (NEON S01 & Gate4 R2.3)..."
$k3Json = (& $OdinBenchExe --k3) | Out-String | ConvertFrom-Json
$k3RealJson = (& $OdinBenchExe --k3-real) | Out-String | ConvertFrom-Json

function Get-Median([double[]]$vals) {
    $sorted = $vals | Sort-Object
    $n = $sorted.Count
    if ($n % 2 -eq 1) { return [double]$sorted[[int](($n - 1) / 2)] }
    return ([double]$sorted[($n / 2) - 1] + [double]$sorted[$n / 2]) / 2.0
}

Write-Host "[4/4] Running $Reps rotated, sweep-level interleaved K4 repetitions (10K / 100K / 500K)..."
$scales = @(10000, 100000, 500000)
$k4Results = [ordered]@{}

foreach ($sc in $scales) {
    $odinRuns = @()
    $rustRuns = @()
    $crossoverRuns = @()
    for ($rep = 1; $rep -le $Reps; $rep++) {
        $odinFirst = (($rep + $sc) % 2 -eq 1)
        $extra = if ($sc -eq 100000 -or $sc -eq 500000) { "--crossover" } else { "" }
        if ($odinFirst) {
            $oj = if ($extra) { (& $OdinBenchExe --docs $sc $extra) } else { (& $OdinBenchExe --docs $sc) }
            $rj = (& $RustBenchExe --docs $sc)
        } else {
            $rj = (& $RustBenchExe --docs $sc)
            $oj = if ($extra) { (& $OdinBenchExe --docs $sc $extra) } else { (& $OdinBenchExe --docs $sc) }
        }
        $oObj = $oj.Trim() | ConvertFrom-Json
        $rObj = $rj.Trim() | ConvertFrom-Json
        if ($oObj.opp0_top0 -ne $rObj.rust_top0) {
            throw "Cross-language Opp0 parity mismatch at scale=${sc}: odin=$($oObj.opp0_top0) rust=$($rObj.rust_top0)"
        }
        if ($oObj.crossover.Count -gt 0) {
            $crossoverRuns += [ordered]@{ rep = $rep; slices = $oObj.crossover }
        }
        $odinRuns += $oObj
        $rustRuns += $rObj
        Write-Host ("  Scale {0,6} Rep {1}: Rust={2,6:N2}ms | O-SLGD={3,6:N2}ms | ZF-SPL={4,6:N2}ms | O-ZFX={5,6:N2}ms | O-LXQ+={6,6:N2}ms | ZF-BXQ+={7,6:N2}ms | ACLskip={8:N1}%" -f `
            $sc, $rep, $rObj.rust_bm25f_ms, $oObj.o_slgd_ms, $oObj.zf_spl_ms, $oObj.o_zfx_ms, $oObj.o_lxq_ms, $oObj.zf_bxq_ms, $oObj.zf_bxq_acl_skip_pct)
    }

    $medRust    = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.rust_bm25f_ms })), 3)
    $medOdinOpp = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.odin_opp0_ms })), 3)
    $medSlgd    = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.slgd_ms })), 3)
    $medBspl    = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.bspl_ms })), 3)
    $medQld     = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.qld_ms })), 3)
    $medLxq     = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.lxq_ms })), 3)
    $medBxq     = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.bxq_ms })), 3)
    $medOSlgd   = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.o_slgd_ms })), 3)
    $medZfSpl   = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.zf_spl_ms })), 3)
    $medOZfx    = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.o_zfx_ms })), 3)
    $medOLxq    = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.o_lxq_ms })), 3)
    $medZfBxq   = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.zf_bxq_ms })), 3)

    $k4Results["scale_$sc"] = [ordered]@{
        docs                         = $sc
        queries                      = $odinRuns[0].queries
        index_config                 = "v1.3 (ib_delta=0.10, ib_c=1.0, zfspl_k0=1.0, mlm_gamma_dir=1.5)"
        rust_bm25f_median_ms         = $medRust
        odin_opp0_median_ms          = $medOdinOpp
        slgd_median_ms               = $medSlgd
        bspl_median_ms               = $medBspl
        mlm_qld_median_ms            = $medQld
        lxq_median_ms                = $medLxq
        bxq_median_ms                = $medBxq
        o_slgd_median_ms             = $medOSlgd
        zf_spl_median_ms             = $medZfSpl
        o_zfx_median_ms              = $medOZfx
        o_lxq_median_ms              = $medOLxq
        zf_bxq_median_ms             = $medZfBxq
        speedup_slgd_vs_rust         = [math]::Round($medRust / $medSlgd, 2)
        speedup_bxq_vs_rust          = [math]::Round($medRust / $medBxq, 2)
        speedup_oslgd_vs_rust        = [math]::Round($medRust / $medOSlgd, 2)
        speedup_zfspl_vs_rust        = [math]::Round($medRust / $medZfSpl, 2)
        speedup_ozfx_vs_rust         = [math]::Round($medRust / $medOZfx, 2)
        speedup_olxq_vs_rust         = [math]::Round($medRust / $medOLxq, 2)
        speedup_zfbxq_vs_rust        = [math]::Round($medRust / $medZfBxq, 2)
        lxq_overhead_vs_slgd_pct     = [math]::Round((($medLxq - $medSlgd) / $medSlgd) * 100.0, 2)
        bxq_overhead_vs_bspl_pct     = [math]::Round((($medBxq - $medBspl) / $medBspl) * 100.0, 2)
        ozfx_overhead_vs_oslgd_pct   = [math]::Round((($medOZfx - $medOSlgd) / $medOSlgd) * 100.0, 2)
        ozfx_overhead_vs_zfspl_pct   = [math]::Round((($medOZfx - $medZfSpl) / $medZfSpl) * 100.0, 2)
        olxq_overhead_vs_oslgd_pct   = [math]::Round((($medOLxq - $medOSlgd) / $medOSlgd) * 100.0, 2)
        zfbxq_overhead_vs_zfspl_pct  = [math]::Round((($medZfBxq - $medZfSpl) / $medZfSpl) * 100.0, 2)
        acl_1pct_skip_pct            = $odinRuns[0].acl_skip_pct
        zf_bxq_acl_1pct_skip_pct     = $odinRuns[0].zf_bxq_acl_skip_pct
        odin_runs                    = $odinRuns
        rust_runs                    = $rustRuns
        crossover_runs               = $crossoverRuns
    }
    if ($sc -eq 500000) {
        $k4Results["scale_$sc"]["a017_vs_a018_hoist_speedup"] = [ordered]@{
            a017_zf_spl_ms    = 323.191
            a018_zf_spl_ms    = $medZfSpl
            zf_spl_speedup_x  = [math]::Round(323.191 / $medZfSpl, 3)
            a017_o_zfx_ms     = 341.207
            a018_o_zfx_ms     = $medOZfx
            o_zfx_speedup_x   = [math]::Round(341.207 / $medOZfx, 3)
            a017_zf_bxq_ms    = 399.135
            a018_zf_bxq_ms    = $medZfBxq
            zf_bxq_speedup_x  = [math]::Round(399.135 / $medZfBxq, 3)
        }
    }
}

$receipt = [ordered]@{
    schema           = "orraea-odin-syve-bakeoff-v1"
    generated_utc    = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    odin_compiler    = (& $OdinExe version).Trim()
    odin_flags       = "-o:speed -microarch:native -vet -vet-packages:syve (bounds checks ON)"
    reps             = $Reps
    odin_bin_sha256  = $OdinHash
    rust_bin_sha256  = $RustHash
    source_manifest = "results/SYVE-SOURCE-MANIFEST-V01.json"
    source_manifest_sha256 = $sourceManifestHash
    gate_k3_quality  = $k3Json
    gate_k3_real     = $k3RealJson
    gate_k4_bakeoff  = $k4Results
}

$receiptPath = Join-Path $PkgDir "SYVE-BAKEOFF-RECEIPT.json"
$receipt | ConvertTo-Json -Depth 10 | Set-Content -Path $receiptPath -Encoding UTF8
$receiptHash = (Get-FileHash -Path $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$receiptHash  SYVE-BAKEOFF-RECEIPT.json" | Set-Content -Path "$receiptPath.sha256" -Encoding ASCII
Write-Host "Receipt written: $receiptPath (sha256: $receiptHash)"
