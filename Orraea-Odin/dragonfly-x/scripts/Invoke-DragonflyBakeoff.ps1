param(
    [int]$Reps = 5
)

$ErrorActionPreference = "Stop"
$OdinExe = "C:\Tools\Odin\dev-2026-12\odin.exe"
$PkgDir = "C:\code land\clean-rust\Orraea-Odin\dragonfly-x"
$RustBenchDir = Join-Path $PkgDir "rust_bench"
$TargetDir = "C:\orraea-odin-target"
$RustTargetDir = Join-Path $TargetDir "rust-target"
$OdinExeOut = Join-Path $TargetDir "dragonfly-x-bench.exe"

if (-not (Test-Path $TargetDir)) { New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null }

Write-Host "[1/4] Building Rust baselines (dragonfly-aho R2 + dragonfly-aho-dw, --release --offline)..."
cargo build --release --offline --manifest-path (Join-Path $RustBenchDir "Cargo.toml") --target-dir $RustTargetDir
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$RustExeOut = Join-Path $RustTargetDir "release\dragonfly-rust-bench.exe"
$RustHash = (Get-FileHash -Path $RustExeOut -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "  Built $RustExeOut (sha256: $RustHash)"

Write-Host "[2/4] Building Odin Dragonfly-X (-o:speed -microarch:native, bounds checks ON)..."
Push-Location $PkgDir
& $OdinExe build bench -collection:dragonfly_x=src -collection:kitsune_origin_slp="..\kitsune-origin-slp\src" -collection:kitsune="..\kitsune-fst\src" -o:speed -microarch:native -out:$OdinExeOut
if ($LASTEXITCODE -ne 0) { Pop-Location; exit $LASTEXITCODE }
Pop-Location
$OdinHash = (Get-FileHash -Path $OdinExeOut -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "  Built $OdinExeOut (sha256: $OdinHash)"

function Get-Median([double[]]$Values) {
    $sorted = $Values | Sort-Object
    $n = $sorted.Count
    if ($n -eq 0) { return 0.0 }
    if ($n % 2 -eq 1) { return [double]$sorted[[int]($n / 2)] }
    return ([double]$sorted[$n / 2 - 1] + [double]$sorted[$n / 2]) / 2.0
}

function To-GiBs([double]$ms) {
    if ($ms -le 0.0) { return 0.0 }
    return [math]::Round((64.0 / 1024.0) / ($ms / 1000.0), 3)
}

Write-Host "[3/4] Running $Reps rotated paired repetitions (Rust vs Odin Dragonfly-X + 17GB SLP)..."
$rustRuns = @()
$odinRuns = @()
$gbRuns   = @()

for ($r = 1; $r -le $Reps; $r++) {
    if ($r % 2 -eq 1) {
        $rsJson = (& $RustExeOut).Trim()
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $odJson = (& $OdinExeOut --mode=bench).Trim()
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    } else {
        $odJson = (& $OdinExeOut --mode=bench).Trim()
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $rsJson = (& $RustExeOut).Trim()
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    $gbJson = (& $OdinExeOut --mode=17gb).Trim()
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $rs = $rsJson | ConvertFrom-Json
    $od = $odJson | ConvertFrom-Json
    $gb = $gbJson | ConvertFrom-Json

    # Verify exact match counts & 64-bit hashes agree across Rust R2, Rust DW, and Odin Dragonfly-X!
    if ($rs.sparse_ov_matches -ne $od.sparse_ov_matches -or $rs.sparse_ov_hash -ne $od.sparse_ov_hash) {
        throw "PARITY MISMATCH sparse_ov: rust=($($rs.sparse_ov_matches),$($rs.sparse_ov_hash)) odin=($($od.sparse_ov_matches),$($od.sparse_ov_hash))"
    }
    if ($rs.sparse_ll_matches -ne $od.sparse_ll_matches -or $rs.sparse_ll_hash -ne $od.sparse_ll_hash) {
        throw "PARITY MISMATCH sparse_ll: rust=($($rs.sparse_ll_matches),$($rs.sparse_ll_hash)) odin=($($od.sparse_ll_matches),$($od.sparse_ll_hash))"
    }
    if ($rs.small_matches -ne $od.small_matches -or $rs.small_hash -ne $od.small_hash) {
        throw "PARITY MISMATCH small: rust=($($rs.small_matches),$($rs.small_hash)) odin=($($od.small_matches),$($od.small_hash))"
    }
    if ($rs.adv_hash -ne $od.adv_hash) {
        throw "PARITY MISMATCH adv: rust=$($rs.adv_hash) odin=$($od.adv_hash)"
    }

    $rustRuns += $rs
    $odinRuns += $od
    $gbRuns   += $gb

    Write-Host ("  rep {0}/{1}: b200k(r2={2}ms dw={3}ms od={4}ms) sp_ov(r2={5}ms dw={6}ms od1={7}ms od4={8}ms) sm(r2={9}ms dw={10}ms od1={11}ms od4={12}ms) adv(r2={13}ms dw={14}ms od={15}ms) slp17gb={16}ms@{17}MiB" -f `
        $r, $Reps, $rs.r2_build_ms, $rs.dw_build_ms, $od.dx_build_ms, `
        $rs.r2_sparse_ov_ms, $rs.dw_sparse_ov_ms, $od.dx_sparse_ov1_ms, $od.dx_sparse_ov4_ms, `
        $rs.r2_small_ov_ms, $rs.dw_small_ov_ms, $od.dx_small_ov1_ms, $od.dx_small_ov4_ms, `
        $rs.r2_adv_ms, $rs.dw_adv_ms, $od.dx_adv_ms, $gb.scan_ms, $gb.peak_rss_mib)
}

$stamp = (Get-Date).ToString("yyyyMMdd-HHmmss")
$outDir = Join-Path $PkgDir "results\bakeoff-$stamp"
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

$medians = [ordered]@{
    build_200k_ms = [ordered]@{
        rust_r2 = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.r2_build_ms })), 3)
        rust_dw = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.dw_build_ms })), 3)
        odin_dx = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.dx_build_ms })), 3)
    }
    sparse_64mb_ov_ms = [ordered]@{
        rust_r2 = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.r2_sparse_ov_ms })), 3)
        rust_dw = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.dw_sparse_ov_ms })), 3)
        odin_1  = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.dx_sparse_ov1_ms })), 3)
        odin_4  = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.dx_sparse_ov4_ms })), 3)
    }
    sparse_64mb_ll_ms = [ordered]@{
        rust_r2 = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.r2_sparse_ll_ms })), 3)
        rust_dw = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.dw_sparse_ll_ms })), 3)
        odin_1  = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.dx_sparse_ll1_ms })), 3)
        odin_4  = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.dx_sparse_ll4_ms })), 3)
    }
    small_64mb_ov_ms = [ordered]@{
        rust_r2 = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.r2_small_ov_ms })), 3)
        rust_dw = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.dw_small_ov_ms })), 3)
        odin_1  = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.dx_small_ov1_ms })), 3)
        odin_4  = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.dx_small_ov4_ms })), 3)
    }
    adversarial_ll_ms = [ordered]@{
        rust_r2 = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.r2_adv_ms })), 3)
        rust_dw = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.dw_adv_ms })), 3)
        odin_dx = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.dx_adv_ms })), 3)
    }
    dynamic_10k_updates_ms = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.dyn_10k_ms })), 3)
    slp_scan_17gb_ms       = [math]::Round((Get-Median ($gbRuns   | ForEach-Object { [double]$_.scan_ms })), 4)
    slp_scan_17gb_rss_mib  = [math]::Round((Get-Median ($gbRuns   | ForEach-Object { [double]$_.peak_rss_mib })), 2)
}

$throughput_gibs = [ordered]@{
    sparse_ov = [ordered]@{
        rust_r2 = To-GiBs $medians.sparse_64mb_ov_ms.rust_r2
        rust_dw = To-GiBs $medians.sparse_64mb_ov_ms.rust_dw
        odin_1  = To-GiBs $medians.sparse_64mb_ov_ms.odin_1
        odin_4  = To-GiBs $medians.sparse_64mb_ov_ms.odin_4
    }
    sparse_ll = [ordered]@{
        rust_r2 = To-GiBs $medians.sparse_64mb_ll_ms.rust_r2
        rust_dw = To-GiBs $medians.sparse_64mb_ll_ms.rust_dw
        odin_1  = To-GiBs $medians.sparse_64mb_ll_ms.odin_1
        odin_4  = To-GiBs $medians.sparse_64mb_ll_ms.odin_4
    }
    small_ov = [ordered]@{
        rust_r2 = To-GiBs $medians.small_64mb_ov_ms.rust_r2
        rust_dw = To-GiBs $medians.small_64mb_ov_ms.rust_dw
        odin_1  = To-GiBs $medians.small_64mb_ov_ms.odin_1
        odin_4  = To-GiBs $medians.small_64mb_ov_ms.odin_4
    }
}

$receipt = [ordered]@{
    schema          = "dragonfly-x-bakeoff-receipt-v1"
    generated_utc   = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    odin_version    = (& $OdinExe version) -join " "
    odin_flags      = "-o:speed -microarch:native (bounds checks ON)"
    rust_binary     = $RustExeOut
    rust_sha256     = $RustHash
    odin_binary     = $OdinExeOut
    odin_sha256     = $OdinHash
    repetitions     = $Reps
    structure_200k  = [ordered]@{
        rust_r2_states      = $rustRuns[0].r2_states
        rust_r2_bytes       = $rustRuns[0].r2_bytes
        rust_dw_slots       = $rustRuns[0].dw_slots
        rust_dw_states      = $rustRuns[0].dw_states
        rust_dw_bytes       = $rustRuns[0].dw_bytes
        odin_dx_dw_slots    = $odinRuns[0].dx_slots
        odin_dx_tails       = $odinRuns[0].dx_tails
        odin_dx_tail_bytes  = $odinRuns[0].dx_tail_pool_bytes
        odin_dx_bytes       = $odinRuns[0].dx_bytes
    }
    parity          = [ordered]@{
        sparse_ov_matches = $odinRuns[0].sparse_ov_matches
        sparse_ov_hash    = $odinRuns[0].sparse_ov_hash
        sparse_ll_matches = $odinRuns[0].sparse_ll_matches
        sparse_ll_hash    = $odinRuns[0].sparse_ll_hash
        small_matches     = $odinRuns[0].small_matches
        small_hash        = $odinRuns[0].small_hash
        slp_17gb_bytes    = $gbRuns[0].expanded_bytes
        slp_17gb_matches  = $gbRuns[0].match_count
    }
    medians         = $medians
    throughput_gibs = $throughput_gibs
    rust_runs       = $rustRuns
    odin_runs       = $odinRuns
    gb_runs         = $gbRuns
}

$receiptPath = Join-Path $outDir "DRAGONFLY-X-BAKEOFF-RECEIPT.json"
$receipt | ConvertTo-Json -Depth 8 | Set-Content -Path $receiptPath -Encoding UTF8
$receiptHash = (Get-FileHash -Path $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$receiptHash  DRAGONFLY-X-BAKEOFF-RECEIPT.json" | Set-Content -Path "$receiptPath.sha256" -Encoding ASCII

Write-Host "[4/4] Receipt written: $receiptPath"
Write-Host "  SHA-256: $receiptHash"
Write-Host ("  SLOTS/BYTES 200k: rust_dw_slots={0} ({1} MiB) vs odin_dx_slots={2} + {3} tails ({4} MiB)" -f `
    $receipt.structure_200k.rust_dw_slots, [math]::Round($receipt.structure_200k.rust_dw_bytes / 1MB, 2), `
    $receipt.structure_200k.odin_dx_dw_slots, $receipt.structure_200k.odin_dx_tails, [math]::Round($receipt.structure_200k.odin_dx_bytes / 1MB, 2))
Write-Host ("  SPARSE 64MB OV (GiB/s): r2={0} | dw={1} | odin_1={2} | odin_4={3}" -f `
    $throughput_gibs.sparse_ov.rust_r2, $throughput_gibs.sparse_ov.rust_dw, $throughput_gibs.sparse_ov.odin_1, $throughput_gibs.sparse_ov.odin_4)
Write-Host ("  SPARSE 64MB LL (GiB/s): r2={0} | dw={1} | odin_1={2} | odin_4={3}" -f `
    $throughput_gibs.sparse_ll.rust_r2, $throughput_gibs.sparse_ll.rust_dw, $throughput_gibs.sparse_ll.odin_1, $throughput_gibs.sparse_ll.odin_4)
Write-Host ("  SMALL  64MB OV (GiB/s): r2={0} | dw={1} | odin_1={2} | odin_4={3}" -f `
    $throughput_gibs.small_ov.rust_r2, $throughput_gibs.small_ov.rust_dw, $throughput_gibs.small_ov.odin_1, $throughput_gibs.small_ov.odin_4)
Write-Host ("  ADVERSARIAL LL: rust_r2={0}ms | rust_dw={1}ms | odin_dx={2}ms" -f `
    $medians.adversarial_ll_ms.rust_r2, $medians.adversarial_ll_ms.rust_dw, $medians.adversarial_ll_ms.odin_dx)
