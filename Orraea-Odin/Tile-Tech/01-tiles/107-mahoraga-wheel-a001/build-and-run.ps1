$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\mahoraga-wheel-a001"
$orraea = "C:\code land\clean-rust\Orraea-Odin"
$outDir = "C:\orraea-odin-target\mahoraga-wheel-a001"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", "-collection:kitsune=$(Join-Path $orraea 'kitsune-fst\src')")

Write-Host "=== [1/3] Native Odin Unit Tests (5 Live Frozen Donors, bounds ON, leak check) ==="
& $Odin test (Join-Path $srcDir "src") -out:(Join-Path $outDir "mahoraga_wheel_test.exe") @flags "-vet-packages:mahoraga_wheel"
if ($LASTEXITCODE -ne 0) { throw "odin test failed" }

Write-Host "=== [2/3] Build & Dual-Pass Determinism Check ==="
$exe = Join-Path $outDir "mahoraga_wheel_cli.exe"
& $Odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main"
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

$r1 = Join-Path $outDir "run1.json"
$r2 = Join-Path $outDir "run2.json"
$fin = Join-Path $outDir "mahoraga_wheel_results.json"
& $exe $r1
if ($LASTEXITCODE -ne 0) { throw "run1 failed" }
& $exe $r2
if ($LASTEXITCODE -ne 0) { throw "run2 failed" }
$h1 = (Get-FileHash $r1 -Algorithm SHA256).Hash.ToLower()
$h2 = (Get-FileHash $r2 -Algorithm SHA256).Hash.ToLower()
Write-Host "DUAL_PASS_SHA256 Run1=$h1 Run2=$h2"
if ($h1 -ne $h2) { throw "Determinism mismatch!" }
Copy-Item -Force $r1 $fin

Write-Host "=== [3/3] Independent Python 3 Oracle ==="
& python (Join-Path $srcDir "oracles\verify_mahoraga_wheel.py") $fin
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
