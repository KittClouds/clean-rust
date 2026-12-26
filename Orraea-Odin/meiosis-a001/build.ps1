$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\meiosis-a001"
$outDir = "C:\orraea-odin-target\meiosis-a001"
$exe    = Join-Path $outDir "meiosis_a001.exe"
$devOut = Join-Path $outDir "dev\meiosis_raw.json"
$devGen = Join-Path $outDir "dev\meiosis_genealogy.json"
$run1   = Join-Path $outDir "fresh_run1\meiosis_raw.json"
$gen1   = Join-Path $outDir "fresh_run1\meiosis_genealogy.json"
$run2   = Join-Path $outDir "fresh_run2\meiosis_raw.json"
$gen2   = Join-Path $outDir "fresh_run2\meiosis_genealogy.json"
$ora    = Join-Path $outDir "oracle_verify.json"

New-Item -ItemType Directory -Force -Path (Join-Path $outDir "dev"), (Join-Path $outDir "fresh_run1"), (Join-Path $outDir "fresh_run2") | Out-Null

Write-Host "=== [1/4] Static Hygiene Scan (src/*.odin: 0 float, 0 do, 0 div/mod) ==="
$files = Get-ChildItem (Join-Path $srcDir "src") -Filter "*.odin"
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
foreach ($f in $files) {
    $lines = Get-Content $f.FullName
    foreach ($ln in $lines) {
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

$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", '-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src')

Write-Host "=== [2/4] odin test src (bounds ON, strict vet, warnings-as-errors) ==="
& odin test (Join-Path $srcDir "src") @flags
if ($LASTEXITCODE -ne 0) { throw "odin test failed: $LASTEXITCODE" }

Write-Host "=== [3/4] Build CLI, DEV sweep, and Dual-Pass FRESH Determinism ==="
& odin build (Join-Path $srcDir "cli") -out:$exe @flags
if ($LASTEXITCODE -ne 0) { throw "odin build failed: $LASTEXITCODE" }

& $exe --out $devOut --genealogy $devGen | Out-Host
if ($LASTEXITCODE -ne 0) { throw "dev run failed: $LASTEXITCODE" }

& $exe --fresh --out $run1 --genealogy $gen1 | Out-Host
if ($LASTEXITCODE -ne 0) { throw "fresh run1 failed: $LASTEXITCODE" }

& $exe --fresh --out $run2 --genealogy $gen2 | Out-Host
if ($LASTEXITCODE -ne 0) { throw "fresh run2 failed: $LASTEXITCODE" }

$h1 = (Get-FileHash $run1 -Algorithm SHA256).Hash.ToLower()
$h2 = (Get-FileHash $run2 -Algorithm SHA256).Hash.ToLower()
$hg1 = (Get-FileHash $gen1 -Algorithm SHA256).Hash.ToLower()
$hg2 = (Get-FileHash $gen2 -Algorithm SHA256).Hash.ToLower()
Write-Host "DETERMINISM raw1=$h1 raw2=$h2 gen1=$hg1 gen2=$hg2"
if ($h1 -ne $h2 -or $hg1 -ne $hg2) { throw "Determinism mismatch!" }

Write-Host "=== [4/4] Independent Python 3 Stdlib Oracle ==="
& python (Join-Path $srcDir "oracles\verify_meiosis.py") $run1 $gen1 $ora
if ($LASTEXITCODE -ne 0) { throw "Oracle failed: $LASTEXITCODE" }

Write-Host "MEIOSIS_BUILD_OK exe=$exe raw_sha256=$h1 gen_sha256=$hg1"
