$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\tilewires-a002"
$a001Dir = "C:\code land\clean-rust\Orraea-Odin\tilewires"
$orraea = "C:\code land\clean-rust\Orraea-Odin"
$outDir = "C:\orraea-odin-target\tilewires-a002"
$exe    = Join-Path $outDir "tilewires_a002.exe"
$run1   = Join-Path $outDir "run1\tw2_raw.json"
$run2   = Join-Path $outDir "run2\tw2_raw.json"
$ora    = Join-Path $outDir "oracle_verify.json"

New-Item -ItemType Directory -Force -Path (Join-Path $outDir "run1"), (Join-Path $outDir "run2") | Out-Null

Write-Host "=== [1/5] Static Hygiene Scan (tilewires-a002/src/*.odin: 0 float, 0 do, 0 div/mod) ==="
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
foreach ($f in (Get-ChildItem (Join-Path $srcDir "src") -Filter "*.odin")) {
    foreach ($ln in (Get-Content $f.FullName)) {
        $code = (($ln -replace "//.*$", "") -replace '"[^"]*"', '""')
        if ($code -match "\b(f16|f32|f64|float)\b") { $floatHits++ }
        if ($code -match "\bdo\b")                 { $doHits++ }
        if ($code -match "/")                      { $divHits++ }
        if ($code -match "%")                      { $modHits++ }
    }
}
Write-Host "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) {
    throw "Static hygiene scan failed!"
}

$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", "-collection:kitsune=$(Join-Path $orraea 'kitsune-fst\src')")

Write-Host "=== [2/5] Inherited TileWires-a001 Regression Tests (frozen tilewires/src) ==="
& odin test (Join-Path $a001Dir "src") @flags "-vet-packages:tilewires"
if ($LASTEXITCODE -ne 0) { throw "Inherited a001 regression tests failed: $LASTEXITCODE" }

Write-Host "=== [3/5] TileWires-a002 Unit Tests (bounds ON, strict vet on tilewires_a002) ==="
& odin test (Join-Path $srcDir "src") @flags "-vet-packages:tilewires_a002"
if ($LASTEXITCODE -ne 0) { throw "odin test a002 failed: $LASTEXITCODE" }

Write-Host "=== [4/5] Build CLI & Dual-Pass Determinism ==="
& odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main"
if ($LASTEXITCODE -ne 0) { throw "odin build failed: $LASTEXITCODE" }

& $exe --out $run1 | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run1 failed: $LASTEXITCODE" }
& $exe --out $run2 | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run2 failed: $LASTEXITCODE" }

$h1 = (Get-FileHash $run1 -Algorithm SHA256).Hash.ToLower()
$h2 = (Get-FileHash $run2 -Algorithm SHA256).Hash.ToLower()
Write-Host "DETERMINISM run1=$h1 run2=$h2"
if ($h1 -ne $h2) { throw "Determinism mismatch!" }

Write-Host "=== [5/5] Independent Python 3 Stdlib Oracle ==="
& python (Join-Path $srcDir "oracles\verify_tw2.py") $run1 $ora
if ($LASTEXITCODE -ne 0) { throw "Oracle failed: $LASTEXITCODE" }

Write-Host "TW2_BUILD_OK exe=$exe raw_sha256=$h1"
