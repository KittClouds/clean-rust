param(
    [int]$Reps = 5
)

$ErrorActionPreference = "Stop"
$OdinExe   = "C:\Tools\Odin\dev-2026-12\odin.exe"
$PkgDir    = "C:\code land\clean-rust\Orraea-Odin\pharos-eyes"
$TargetDir = "C:\orraea-odin-target"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

$RustTarget  = Join-Path $TargetDir "rust-target"
$RustExe     = Join-Path $RustTarget "release\pharos-eyes-rust-bench.exe"
$OdinBench   = Join-Path $TargetDir "pharos-eyes-bench.exe"

Write-Host "[1/4] Building Rust Three-Eyes baseline (dragonfly-alex + dragonfly-nfa + dragonfly-lev-chrysalis, --offline)..."
cargo build --release --offline --manifest-path (Join-Path $PkgDir "rust_bench\Cargo.toml") --target-dir $RustTarget
if ($LASTEXITCODE -ne 0) { throw "Rust build failed" }

Write-Host "[2/4] Building Odin pharos-eyes (-o:speed -microarch:native, bounds checks ON)..."
$OdinSrc = Join-Path $PkgDir "src"
& $OdinExe build (Join-Path $PkgDir "bench") `
    "-collection:pharos_eyes=$OdinSrc" `
    "-collection:kitsune_origin_slp=C:\code land\clean-rust\Orraea-Odin\kitsune-origin-slp\src" `
    "-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src" `
    -o:speed -microarch:native -vet -vet-packages:pharos_eyes "-out:$OdinBench"
if ($LASTEXITCODE -ne 0) { throw "Odin build failed" }

$RustHash = (Get-FileHash -Path $RustExe -Algorithm SHA256).Hash.ToLowerInvariant()
$OdinHash = (Get-FileHash -Path $OdinBench -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "  Rust exe sha256: $RustHash"
Write-Host "  Odin exe sha256: $OdinHash"

Write-Host "[3/4] Running $Reps rotated paired repetitions across E1..E4..."
$rustRuns = @()
$odinRuns = @()

for ($rep = 1; $rep -le $Reps; $rep++) {
    if ($rep % 2 -eq 1) {
        $rj = (& $RustExe).Trim() | ConvertFrom-Json
        $oj = (& $OdinBench).Trim() | ConvertFrom-Json
    } else {
        $oj = (& $OdinBench).Trim() | ConvertFrom-Json
        $rj = (& $RustExe).Trim() | ConvertFrom-Json
    }
    $rustRuns += $rj
    $odinRuns += $oj

    # Strict cross-language parity checks on every single rep
    if ($rj.e1_hits -ne $oj.e1_hits -or $rj.e1_hash -ne $oj.e1_hash) {
        throw "E1 mismatch on rep ${rep}: rust=($($rj.e1_hits), $($rj.e1_hash)) odin=($($oj.e1_hits), $($oj.e1_hash))"
    }
    if ($rj.e2_exact -ne $oj.e2_exact -or $rj.e2_struct -ne $oj.e2_struct -or $rj.e2_approx -ne $oj.e2_approx -or $rj.e2_hash -ne $oj.e2_hash) {
        throw "E2 mismatch on rep ${rep}: rust=($($rj.e2_exact),$($rj.e2_struct),$($rj.e2_approx),$($rj.e2_hash)) odin=($($oj.e2_exact),$($oj.e2_struct),$($oj.e2_approx),$($oj.e2_hash))"
    }
    if ($rj.e3_exact -ne $oj.e3_exact -or $rj.e3_struct -ne $oj.e3_struct -or $rj.e3_approx -ne $oj.e3_approx -or $rj.e3_hash -ne $oj.e3_hash) {
        throw "E3 mismatch on rep ${rep}: rust=($($rj.e3_exact),$($rj.e3_struct),$($rj.e3_approx),$($rj.e3_hash)) odin=($($oj.e3_exact),$($oj.e3_struct),$($oj.e3_approx),$($oj.e3_hash))"
    }
    if ($rj.e4_hits -ne $oj.e4_hits) {
        throw "E4 mismatch on rep ${rep}: rust=$($rj.e4_hits) odin=$($oj.e4_hits)"
    }
    if ($oj.e3_parts -lt 4) {
        throw "E3 expected >=4 partitions, got $($oj.e3_parts)"
    }
    Write-Host ("  Rep {0}: E1 R={1:N3}ms O={2:N3}ms | E2 R={3:N3}ms O={4:N3}ms | E3 R={5:N3}ms O={6:N3}ms | E4 R={7:N3}ms O={8:N3}ms" -f `
        $rep, $rj.e1_ms, $oj.e1_ms, $rj.e2_ms, $oj.e2_ms, $rj.e3_ms, $oj.e3_ms, $rj.e4_ms, $oj.e4_ms)
}

function Get-Median([double[]]$vals) {
    $sorted = $vals | Sort-Object
    $n = $sorted.Count
    if ($n % 2 -eq 1) { return [double]$sorted[[int](($n - 1) / 2)] }
    return ([double]$sorted[($n / 2) - 1] + [double]$sorted[$n / 2]) / 2.0
}

$med = [ordered]@{
    e1_exact_200k_64kb = [ordered]@{
        rust_ms = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.e1_ms })), 3)
        odin_ms = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.e1_ms })), 3)
    }
    e2_compose_three_eyes_64kb = [ordered]@{
        rust_ms = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.e2_ms })), 3)
        odin_ms = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.e2_ms })), 3)
    }
    e3_heavy_256kb_partitioned = [ordered]@{
        rust_ms = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.e3_ms })), 3)
        odin_ms = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.e3_ms })), 3)
    }
    e4_selective_approx_200k = [ordered]@{
        rust_ms = [math]::Round((Get-Median ($rustRuns | ForEach-Object { [double]$_.e4_ms })), 3)
        odin_ms = [math]::Round((Get-Median ($odinRuns | ForEach-Object { [double]$_.e4_ms })), 3)
    }
}
foreach ($k in $med.Keys) {
    $r = $med[$k].rust_ms
    $o = $med[$k].odin_ms
    $med[$k]["speedup_odin_vs_rust"] = if ($o -gt 0) { [math]::Round($r / $o, 2) } else { 0.0 }
}

$receipt = [ordered]@{
    schema          = "orraea-odin-pharos-eyes-bakeoff-v1"
    generated_utc   = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    odin_compiler   = (& $OdinExe version).Trim()
    odin_flags      = "-o:speed -microarch:native -vet -vet-packages:pharos_eyes (bounds checks ON)"
    rust_profile    = "--release --offline (bounds checks ON, forbid(unsafe_code))"
    reps            = $Reps
    rust_bin_sha256 = $RustHash
    odin_bin_sha256 = $OdinHash
    parity_verified = [ordered]@{
        doc64_bytes  = $odinRuns[0].doc64_bytes
        doc256_bytes = $odinRuns[0].doc256_bytes
        e1_hits      = $odinRuns[0].e1_hits
        e1_hash      = $odinRuns[0].e1_hash
        e2_exact     = $odinRuns[0].e2_exact
        e2_struct    = $odinRuns[0].e2_struct
        e2_approx    = $odinRuns[0].e2_approx
        e3_exact     = $odinRuns[0].e3_exact
        e3_struct    = $odinRuns[0].e3_struct
        e3_approx    = $odinRuns[0].e3_approx
        e3_parts     = $odinRuns[0].e3_parts
        e4_hits      = $odinRuns[0].e4_hits
    }
    medians         = $med
    rust_runs       = $rustRuns
    odin_runs       = $odinRuns
}

$receiptPath = Join-Path $PkgDir "EYES-BAKEOFF-RECEIPT.json"
$receipt | ConvertTo-Json -Depth 8 | Set-Content -Path $receiptPath -Encoding UTF8
$receiptHash = (Get-FileHash -Path $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$receiptHash  EYES-BAKEOFF-RECEIPT.json" | Set-Content -Path "$receiptPath.sha256" -Encoding ASCII

Write-Host "[4/4] Gate E5 Receipt Written: $receiptPath (sha256: $receiptHash)"
foreach ($k in $med.Keys) {
    Write-Host ("  {0}: rust={1}ms | odin={2}ms | speedup={3}x" -f $k, $med[$k].rust_ms, $med[$k].odin_ms, $med[$k].speedup_odin_vs_rust)
}
