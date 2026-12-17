param(
    [int]$Reps = 5
)

$ErrorActionPreference = "Stop"
$OdinExe   = "C:\Tools\Odin\dev-2026-12\odin.exe"
$PkgDir    = "C:\code land\clean-rust\Orraea-Odin\syve-weave"
$TargetDir = "D:\orraea-odin-target"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

$BenchExe = Join-Path $TargetDir "syve-weave-bench.exe"

# 1. Source manifest
$sourceFiles = @(
    Get-ChildItem -LiteralPath (Join-Path $PkgDir "src"), (Join-Path $PkgDir "bench") -Recurse -File -Filter "*.odin"
    Get-Item -LiteralPath $PSCommandPath
) | Sort-Object { $_.FullName.ToLowerInvariant() }
$manifest = [ordered]@{
    schema = "orraea-odin-syve-weave-source-manifest-v1"
    files  = @($sourceFiles | ForEach-Object {
        $rel = $_.FullName.Substring($PkgDir.TrimEnd('\').Length + 1).Replace('\', '/')
        [ordered]@{
            path   = $rel
            bytes  = $_.Length
            sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    })
}
$manifestPath = Join-Path $PkgDir "results\SYVE-WEAVE-SOURCE-MANIFEST-V01.json"
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $manifestPath) | Out-Null
$manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
$manifestHash = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$manifestHash  SYVE-WEAVE-SOURCE-MANIFEST-V01.json" | Set-Content -LiteralPath "$manifestPath.sha256" -Encoding ASCII

Write-Host "[1/3] Building syve-weave bench (-o:speed -microarch:native -vet -vet-packages:syve_weave, bounds checks ON)..."
& $OdinExe build (Join-Path $PkgDir "bench") -o:speed -microarch:native -vet -vet-packages:syve_weave "-out:$BenchExe"
if ($LASTEXITCODE -ne 0) { throw "Odin build failed" }
$BenchHash = (Get-FileHash -LiteralPath $BenchExe -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "  Bench exe sha256: $BenchHash"

Write-Host "[2/3] Running Gate R2-K3 (Real-Corpus Causal Ablation Ladder + 10,000-Resample Paired Bootstrap)..."
$k3RealJson = (& $BenchExe --k3-real) | Out-String | ConvertFrom-Json

function Get-Median([double[]]$vals) {
    $sorted = $vals | Sort-Object
    $n = $sorted.Count
    if ($n % 2 -eq 1) { return [double]$sorted[[int](($n - 1) / 2)] }
    return ([double]$sorted[($n / 2) - 1] + [double]$sorted[$n / 2]) / 2.0
}

Write-Host "[3/3] Running Gate R2-K4 ($Reps reps at 10K / 100K / 500K across g = 8, 32, 128)..."
$k4Results = [ordered]@{}
foreach ($sc in @(10000, 100000, 500000)) {
    $runs = @()
    for ($rep = 1; $rep -le $Reps; $rep++) {
        $oj = (& $BenchExe --k4 --docs $sc) | Out-String
        $oObj = $oj.Trim() | ConvertFrom-Json
        $runs += $oObj
        $s8   = $oObj.slices | Where-Object { $_.groups -eq 8 }
        $s32  = $oObj.slices | Where-Object { $_.groups -eq 32 }
        $s128 = $oObj.slices | Where-Object { $_.groups -eq 128 }
        Write-Host ("  Scale {0,6} Rep {1}: g8(W-Lin={2,5:N2}ms, W-Quad={3,5:N2}ms) | g32(W-Lin={4,6:N2}ms, W-Quad={5,6:N2}ms) | g128(W-Lin={6,6:N2}ms) | ws_win={7:N1}KiB" -f `
            $sc, $rep, $s8.wtaat_lin_ms, $s8.wtaat_quad_ms, $s32.wtaat_lin_ms, $s32.wtaat_quad_ms, $s128.wtaat_lin_ms, $oObj.ws_windowed_kib)
    }

    $sliceMeds = @()
    foreach ($gsz in @(8, 32, 128)) {
        $ss = @($runs | ForEach-Object { $_.slices | Where-Object { $_.groups -eq $gsz } })
        $sliceMeds += [ordered]@{
            groups                = $gsz
            taat_lin_median_ms    = [math]::Round((Get-Median ($ss | ForEach-Object { [double]$_.taat_lin_ms })), 3)
            wtaat_lin_median_ms   = [math]::Round((Get-Median ($ss | ForEach-Object { [double]$_.wtaat_lin_ms })), 3)
            wtaat_quad_median_ms  = [math]::Round((Get-Median ($ss | ForEach-Object { [double]$_.wtaat_quad_ms })), 3)
            adaptive_lin_median_ms= [math]::Round((Get-Median ($ss | ForEach-Object { [double]$_.adaptive_lin_ms })), 3)
            zfbxq_wtaat_median_ms = [math]::Round((Get-Median ($ss | ForEach-Object { [double]$_.zfbxq_wtaat_ms })), 3)
            acl1pct_median_ms     = [math]::Round((Get-Median ($ss | ForEach-Object { [double]$_.acl1pct_ms })), 3)
            acl1pct_skip_pct      = $ss[0].acl1pct_skip_pct
            win_skips_lin         = $ss[0].win_skips_lin
            win_skips_quad        = $ss[0].win_skips_quad
            ws_windowed_bytes     = $ss[0].ws_windowed_bytes
            ws_full_bytes         = $ss[0].ws_full_bytes
        }
    }
    $k4Results["scale_$sc"] = [ordered]@{
        docs            = $sc
        ws_windowed_kib = $runs[0].ws_windowed_kib
        ws_full_mib     = $runs[0].ws_full_mib
        slice_medians   = $sliceMeds
        runs            = $runs
    }
}

$receipt = [ordered]@{
    schema                 = "orraea-odin-syve-weave-receipt-v1"
    generated_utc          = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    odin_compiler          = (& $OdinExe version).Trim()
    odin_flags             = "-o:speed -microarch:native -vet -vet-packages:syve_weave (bounds checks ON)"
    ring1_pinned_receipt   = "e9dc07147fd4a27e7ceaf81c9077b11394152e909b0004cab7f6d8de72ee2c34"
    reps                   = $Reps
    bench_bin_sha256       = $BenchHash
    source_manifest        = "results/SYVE-WEAVE-SOURCE-MANIFEST-V01.json"
    source_manifest_sha256 = $manifestHash
    gate_r2_k3_real        = $k3RealJson
    gate_r2_k4_scale       = $k4Results
}

$receiptPath = Join-Path $PkgDir "SYVE-WEAVE-RECEIPT.json"
$receipt | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $receiptPath -Encoding UTF8
$receiptHash = (Get-FileHash -LiteralPath $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$receiptHash  SYVE-WEAVE-RECEIPT.json" | Set-Content -LiteralPath "$receiptPath.sha256" -Encoding ASCII
Write-Host "Receipt written: $receiptPath (sha256: $receiptHash)"
