$ErrorActionPreference = "Stop"

$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$PkgDir = "C:\code land\clean-rust\Orraea-Odin\liquitsugi-a002"
$TargetDir = "C:\orraea-odin-target\liquitsugi-a002"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

$CommonFlags = @(
    "-vet",
    "-vet-nil-deref",
    "-vet-uninitialized",
    "-vet-atomic-access",
    "-warnings-as-errors",
    "-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
)

Write-Host "=== 1. Running liquitsugi-a001 regression check (frozen Tile #100 untouched) ==="
& $Odin test "C:\code land\clean-rust\Orraea-Odin\liquitsugi-a001\src" -out:(Join-Path $TargetDir "a001_regression_test.exe") -o:speed -microarch:native -vet-packages:liquitsugi @CommonFlags
if ($LASTEXITCODE -ne 0) { throw "a001 regression test failed" }

Write-Host "=== 2. Running liquitsugi-a002 odin test (bounds ON, strict vet, leak check) ==="
& $Odin test (Join-Path $PkgDir "src") -out:(Join-Path $TargetDir "liquitsugi_a002_test.exe") -o:speed -microarch:native -vet-packages:liquitsugi_a002 @CommonFlags
if ($LASTEXITCODE -ne 0) { throw "a002 odin test failed" }

Write-Host "=== 3. Building liquitsugi-a002 CLI benchmark harness ==="
$CliExe = Join-Path $TargetDir "liquitsugi_a002_cli.exe"
& $Odin build (Join-Path $PkgDir "cli") -out:$CliExe -o:speed -microarch:native -vet-packages:main @CommonFlags
if ($LASTEXITCODE -ne 0) { throw "a002 cli build failed" }

Write-Host "=== 4. Running Dual-Pass Determinism Check (including LKJ2 binary disk file!) ==="
$Run1 = Join-Path $TargetDir "liquitsugi-a002-run1.json"
$Run2 = Join-Path $TargetDir "liquitsugi-a002-run2.json"
$J1 = Join-Path $TargetDir "cold_journal_run1.lkj2"
$J2 = Join-Path $TargetDir "cold_journal_run2.lkj2"
$FinalJson = Join-Path $TargetDir "liquitsugi-a002-results.json"
$FinalJ = Join-Path $TargetDir "cold_journal.lkj2"

& $CliExe $Run1 $J1
if ($LASTEXITCODE -ne 0) { throw "CLI run 1 failed" }
& $CliExe $Run2 $J2
if ($LASTEXITCODE -ne 0) { throw "CLI run 2 failed" }

$null = Get-Content $Run1 -Raw | ConvertFrom-Json
$null = Get-Content $Run2 -Raw | ConvertFrom-Json

$strip1 = (Get-Content $Run1 -Raw) -replace '"[^"]*_us": \d+', '"TIMING_STRIPPED": 0'
$strip2 = (Get-Content $Run2 -Raw) -replace '"[^"]*_us": \d+', '"TIMING_STRIPPED": 0'
$h1 = [System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.Text.Encoding]::UTF8.GetBytes($strip1))).Replace("-","").ToLower()
$h2 = [System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.Text.Encoding]::UTF8.GetBytes($strip2))).Replace("-","").ToLower()
$jh1 = (Get-FileHash $J1 -Algorithm SHA256).Hash.ToLower()
$jh2 = (Get-FileHash $J2 -Algorithm SHA256).Hash.ToLower()
Write-Host "JSON Determinism Hash Run1: $h1"
Write-Host "JSON Determinism Hash Run2: $h2"
Write-Host "LKJ2 Binary Determinism Run1: $jh1"
Write-Host "LKJ2 Binary Determinism Run2: $jh2"
if ($h1 -ne $h2) { throw "JSON DETERMINISM MISMATCH!" }
if ($jh1 -ne $jh2) { throw "LKJ2 BINARY DETERMINISM MISMATCH!" }

Copy-Item -Force $Run1 $FinalJson
Copy-Item -Force $J1 $FinalJ

Write-Host "=== 5. Running Independent Python 3 Oracle (incl. LKJ2 Disk Verify) ==="
python (Join-Path $PkgDir "verify_liquitsugi_a002.py") $FinalJson $FinalJ
if ($LASTEXITCODE -ne 0) { throw "Python oracle failed" }

Write-Host "=== ALL LIQUITSUGI-A002 GATES PASSED ==="
