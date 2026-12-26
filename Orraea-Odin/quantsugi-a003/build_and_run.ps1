$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\quantsugi-a003"
$outDir = "C:\orraea-odin-target\quantsugi-a003"
$exe    = Join-Path $outDir "quantsugi_a003.exe"
$r1     = Join-Path $outDir "quantsugi-a003-run1.json"
$r2     = Join-Path $outDir "quantsugi-a003-run2.json"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-vet-atomic-access", "-disallow-do", "-warnings-as-errors")

Write-Host "[1/4] Frozen quantsugi-a002 regression tests..."
& $Odin test "C:\code land\clean-rust\Orraea-Odin\quantsugi-a002\src" @flags "-vet-packages:quantsugi_a002"
if ($LASTEXITCODE -ne 0) { throw "a002 regression failed" }

Write-Host "[2/4] quantsugi-a003 unit tests..."
& $Odin test (Join-Path $srcDir "src") @flags "-vet-packages:quantsugi_a003"
if ($LASTEXITCODE -ne 0) { throw "a003 unit tests failed" }

Write-Host "[3/4] Build & dual-pass run quantsugi-a003..."
& $Odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main"
if ($LASTEXITCODE -ne 0) { throw "a003 build failed" }
& $exe $r1 | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run1 failed" }
& $exe $r2 | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run2 failed" }

Write-Host "[4/4] Clean-room Python 3 oracle..."
& python (Join-Path $srcDir "verify_quantsugi_a003.py") $r1 $r2
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
