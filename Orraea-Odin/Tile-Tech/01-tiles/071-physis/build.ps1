$ErrorActionPreference = 'Stop'
$repo    = 'C:\code land\clean-rust'
$pkg     = Join-Path $repo 'Orraea-Odin\physis'
$src     = Join-Path $pkg 'src'
$coldDir = Join-Path $pkg 'cold'
$cli     = Join-Path $pkg 'cli'
$oracle  = Join-Path $pkg 'oracles\verify_physis.py'
$target  = 'C:\orraea-odin-target\physis'
$exe     = Join-Path $target 'physis_a001.exe'
$r1      = Join-Path $target 'run1'
$r2      = Join-Path $target 'run2'
$snap    = Join-Path $target 'physis_snapshot.bin'
$snapBad = Join-Path $target 'physis_snapshot_corrupt.bin'

New-Item -ItemType Directory -Force -Path $target, $r1, $r2 | Out-Null
Write-Host "TARGET_DIR=$target"

Write-Host '=== [1/6] Static Arithmetic Hygiene Scan (0 float/do everywhere; 0 div/mod in src/) ==='
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
$floatRx = '\b(f16|f32|f64|f16le|f32le|f64le|f16be|f32be|f64be|float|complex32|complex64|complex128)\b'
$doRx = '\bdo\b'

foreach ($dir in @($src, $coldDir, $cli)) {
  Get-ChildItem -Path $dir -Filter '*.odin' | ForEach-Object {
    $isSrc = ($dir -eq $src)
    $lines = Get-Content $_.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
      $raw = ($lines[$i] -replace '//.*$', '')
      $ns = ($raw -replace '"([^"\\]|\\.)*"', '""')
      if ($ns -match $floatRx) { Write-Host "FLOAT_HIT $($_.Name):$($i+1): $raw"; $floatHits++ }
      if ($ns -match $doRx)    { Write-Host "DO_HIT $($_.Name):$($i+1): $raw"; $doHits++ }
      if ($isSrc) {
        if ($ns -match '/') { Write-Host "DIV_HIT $($_.Name):$($i+1): $raw"; $divHits++ }
        if ($ns -match '%') { Write-Host "MOD_HIT $($_.Name):$($i+1): $raw"; $modHits++ }
      }
    }
  }
}
Write-Host "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) { throw "Static hygiene scan failed" }

Write-Host '=== [2/6] odin test src (bounds ON, strict vet, warnings-as-errors) ==='
& odin test $src -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -vet-packages:physis "-out:$target\physis_test.exe"
if ($LASTEXITCODE -ne 0) { throw "odin test physis failed: $LASTEXITCODE" }

Write-Host '=== [3/6] odin build cli ==='
& odin build $cli -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors "-out:$exe"
if ($LASTEXITCODE -ne 0) { throw "odin build physis cli failed: $LASTEXITCODE" }

Write-Host '=== [4/6] Dual-pass determinism (run1 == run2 byte-identical) ==='
& $exe --out-dir $r1
if ($LASTEXITCODE -ne 0) { throw "run1 failed" }
& $exe --out-dir $r2
if ($LASTEXITCODE -ne 0) { throw "run2 failed" }
$h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 'physis_run_raw.json')).Hash.ToLower()
$h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 'physis_run_raw.json')).Hash.ToLower()
Write-Host "physis_run_raw.json  run1=$h1  run2=$h2"
if ($h1 -ne $h2) { throw "Determinism mismatch: $h1 != $h2" }

Write-Host '=== [5/6] Cold Binary Snapshot Write / Verify / Corrupt Refuse ==='
$cw = & $exe --cold-file $snap --cold-write
Write-Host $cw
if ($LASTEXITCODE -ne 0) { throw "cold-write failed" }
$cv = & $exe --cold-file $snap --cold-verify
Write-Host $cv
if ($LASTEXITCODE -ne 0) { throw "cold-verify failed" }
Copy-Item -Force $snap $snapBad
$bytes = [System.IO.File]::ReadAllBytes($snapBad)
$mid = [Math]::Floor($bytes.Length / 2)
$bytes[$mid] = $bytes[$mid] -bxor 0x55
[System.IO.File]::WriteAllBytes($snapBad, $bytes)
$cc = & $exe --cold-file $snapBad --cold-corrupt-verify
Write-Host $cc
if ($LASTEXITCODE -ne 0) { throw "cold-corrupt-verify failed" }

Write-Host '=== [6/6] Independent Python Stdlib Oracle ==='
python -I -B $oracle (Join-Path $r1 'physis_run_raw.json') (Join-Path $target 'oracle_verify.json')
if ($LASTEXITCODE -ne 0) { throw "verify_physis.py failed" }

$exeH = (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower()
$exeS = (Get-Item $exe).Length
$snapH = (Get-FileHash -Algorithm SHA256 $snap).Hash.ToLower()
$snapS = (Get-Item $snap).Length
Write-Host "PHYSIS_BUILD_AND_VERIFY_OK exe_bytes=$exeS exe_sha256=$exeH snap_bytes=$snapS snap_sha256=$snapH raw_sha256=$h1"
