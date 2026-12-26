$ErrorActionPreference = 'Stop'
$pkg    = $PSScriptRoot
$lab    = Split-Path -Parent $pkg
$src    = Join-Path $pkg 'src'
$cli    = Join-Path $pkg 'cli'
$target = 'C:\orraea-odin-target\synaptogenesis-frozen'
$exe    = Join-Path $target 'synaptogenesis_frozen.exe'
$r1     = Join-Path $target 'run1\sg_frozen_raw.json'
$r2     = Join-Path $target 'run2\sg_frozen_raw.json'
$coll   = "-collection:kitsune=$lab\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $target, (Split-Path $r1), (Split-Path $r2) | Out-Null

Write-Host '=== [1/4] Static Hygiene Scan (src/*.odin: 0 float, 0 do, 0 div/mod) ==='
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
$floatRx = '\b(f16|f32|f64|float|complex32|complex64|complex128)\b'
$doRx = '\bdo\b'
Get-ChildItem -Path $src -Filter '*.odin' | ForEach-Object {
  $lines = Get-Content $_.FullName
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $raw = ($lines[$i] -replace '//.*$', '')
    $ns  = ($raw -replace '"([^"\\]|\\.)*"', '""')
    if ($ns -match $floatRx) { Write-Host "FLOAT_HIT $($_.Name):$($i+1): $raw"; $floatHits++ }
    if ($ns -match $doRx)    { Write-Host "DO_HIT $($_.Name):$($i+1): $raw"; $doHits++ }
    if ($ns -match '/')      { Write-Host "DIV_HIT $($_.Name):$($i+1): $raw"; $divHits++ }
    if ($ns -match '%')      { Write-Host "MOD_HIT $($_.Name):$($i+1): $raw"; $modHits++ }
  }
}
Write-Host "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) { throw "Static hygiene scan failed" }

Write-Host '=== [2/4] odin test src (bounds ON, strict vet, warnings-as-errors) ==='
& odin test $src -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -vet-packages:synaptogenesis_frozen $coll "-out:$target\sg_frozen_test.exe"
if ($LASTEXITCODE -ne 0) { throw "odin test failed: $LASTEXITCODE" }

Write-Host '=== [3/4] Build CLI & Dual-Pass Determinism ==='
& odin build $cli -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors $coll "-out:$exe"
if ($LASTEXITCODE -ne 0) { throw "odin build failed: $LASTEXITCODE" }
& $exe --out $r1
if ($LASTEXITCODE -ne 0) { throw "run1 failed" }
& $exe --out $r2
if ($LASTEXITCODE -ne 0) { throw "run2 failed" }
$h1 = (Get-FileHash -Algorithm SHA256 $r1).Hash.ToLower()
$h2 = (Get-FileHash -Algorithm SHA256 $r2).Hash.ToLower()
Write-Host "DETERMINISM run1=$h1 run2=$h2"
if ($h1 -ne $h2) { throw "Determinism mismatch" }

Write-Host '=== [4/4] Independent Python 3 Stdlib Oracle ==='
python -I -B (Join-Path $pkg 'oracles\verify_sg.py') $r1 (Join-Path $target 'oracle_verify.json')
if ($LASTEXITCODE -ne 0) { throw "verify_sg.py failed" }
Write-Host "SG_FROZEN_BUILD_OK exe=$exe raw_sha256=$h1"
