$ErrorActionPreference = "Stop"
$srcDir  = "C:\code land\clean-rust\Orraea-Odin\cold-h-vs-holo-a001"
$orraea  = "C:\code land\clean-rust\Orraea-Odin"
$outDir  = "C:\orraea-odin-target\cold-h-vs-holo-a001"
$exe     = Join-Path $outDir "cold_h_vs_holo.exe"
$raw1    = Join-Path $outDir "run1\ch_raw.json"
$raw2    = Join-Path $outDir "run2\ch_raw.json"
$tim1    = Join-Path $outDir "run1\ch_timing.json"
$tim2    = Join-Path $outDir "run2\ch_timing.json"
$ora     = Join-Path $outDir "oracle_verify.json"

New-Item -ItemType Directory -Force -Path (Join-Path $outDir "run1"), (Join-Path $outDir "run2") | Out-Null

Write-Host "=== [1/4] Static Hygiene Scan (own src/*.odin & cli/*.odin: 0 float, 0 do) ==="
$floatHits = 0; $doHits = 0
foreach ($sub in @("src", "cli")) {
    $files = Get-ChildItem (Join-Path $srcDir $sub) -Filter "*.odin"
    foreach ($f in $files) {
        foreach ($ln in (Get-Content $f.FullName)) {
            $code = (($ln -replace "//.*$", "") -replace '"[^"]*"', '""')
            if ($code -match "\b(f16|f32|f64|float)\b") { $floatHits++ }
            if ($code -match "\bdo\b")                 { $doHits++ }
        }
    }
}
Write-Host "STATIC_SCAN float_hits=$floatHits do_hits=$doHits"
if ($floatHits -ne 0 -or $doHits -ne 0) { throw "Static hygiene scan failed!" }

$baseFlags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", "-collection:kitsune=$(Join-Path $orraea 'kitsune-fst\src')")

Write-Host "=== [2/4] odin test src (bounds ON, strict vet on ch_vs_holo) ==="
& odin test (Join-Path $srcDir "src") @baseFlags "-vet-packages:ch_vs_holo"
if ($LASTEXITCODE -ne 0) { throw "odin test failed: $LASTEXITCODE" }

Write-Host "=== [3/4] Build CLI & Dual-Pass Determinism ==="
& odin build (Join-Path $srcDir "cli") -out:$exe @baseFlags "-vet-packages:main"
if ($LASTEXITCODE -ne 0) { throw "odin build failed: $LASTEXITCODE" }

& $exe --work (Join-Path $outDir "work1") --out $raw1 --timing $tim1 | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run1 failed: $LASTEXITCODE" }
& $exe --work (Join-Path $outDir "work2") --out $raw2 --timing $tim2 | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run2 failed: $LASTEXITCODE" }

$h1 = (Get-FileHash $raw1 -Algorithm SHA256).Hash.ToLower()
$h2 = (Get-FileHash $raw2 -Algorithm SHA256).Hash.ToLower()
Write-Host "DETERMINISM run1=$h1 run2=$h2"
if ($h1 -ne $h2) { throw "Determinism mismatch!" }

Write-Host "=== [4/4] Independent Python 3 Stdlib Oracle ==="
& python (Join-Path $srcDir "oracles\verify_ch.py") $raw1 $ora
if ($LASTEXITCODE -ne 0) { throw "Oracle failed: $LASTEXITCODE" }

Write-Host "CH_BUILD_OK exe=$exe raw_sha256=$h1"
