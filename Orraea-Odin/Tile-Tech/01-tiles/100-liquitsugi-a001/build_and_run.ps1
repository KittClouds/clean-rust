$ErrorActionPreference = "Stop"

$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$PkgDir = "C:\code land\clean-rust\Orraea-Odin\liquitsugi-a001"
$TargetDir = "C:\orraea-odin-target\liquitsugi-a001"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

$VetFlags = @(
    "-vet",
    "-vet-nil-deref",
    "-vet-uninitialized",
    "-vet-atomic-access",
    "-vet-packages:liquitsugi",
    "-warnings-as-errors",
    "-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
)

Write-Host "=== 1. Running liquitsugi-a001 odin test (bounds ON, strict vet, leak check) ==="
& $Odin test (Join-Path $PkgDir "src") -out:(Join-Path $TargetDir "liquitsugi_test.exe") -o:speed -microarch:native @VetFlags
if ($LASTEXITCODE -ne 0) { throw "liquitsugi odin test failed" }

Write-Host "=== 2. Building liquitsugi-a001 CLI benchmark harness ==="
$CliExe = Join-Path $TargetDir "liquitsugi_cli.exe"
& $Odin build (Join-Path $PkgDir "cli") -out:$CliExe -o:speed -microarch:native @VetFlags
if ($LASTEXITCODE -ne 0) { throw "liquitsugi cli build failed" }

Write-Host "=== 3. Running Dual-Pass Determinism Check ==="
$Run1 = Join-Path $TargetDir "liquitsugi-a001-run1.json"
$Run2 = Join-Path $TargetDir "liquitsugi-a001-run2.json"
$FinalJson = Join-Path $TargetDir "liquitsugi-a001-results.json"

& $CliExe $Run1
if ($LASTEXITCODE -ne 0) { throw "CLI run 1 failed" }
& $CliExe $Run2
if ($LASTEXITCODE -ne 0) { throw "CLI run 2 failed" }

$null = Get-Content $Run1 -Raw | ConvertFrom-Json
$null = Get-Content $Run2 -Raw | ConvertFrom-Json

$strip1 = (Get-Content $Run1 -Raw) -replace '"[^"]*_us": \d+', '"TIMING_STRIPPED": 0'
$strip2 = (Get-Content $Run2 -Raw) -replace '"[^"]*_us": \d+', '"TIMING_STRIPPED": 0'
$h1 = [System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.Text.Encoding]::UTF8.GetBytes($strip1))).Replace("-","").ToLower()
$h2 = [System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.Text.Encoding]::UTF8.GetBytes($strip2))).Replace("-","").ToLower()
Write-Host "Determinism Hash Run1: $h1"
Write-Host "Determinism Hash Run2: $h2"
if ($h1 -ne $h2) { throw "DETERMINISM MISMATCH between Run1 and Run2!" }

Copy-Item -Force $Run1 $FinalJson

Write-Host "=== 4. Running Independent Python 3 Oracle ==="
python (Join-Path $PkgDir "verify_liquitsugi.py") $FinalJson
if ($LASTEXITCODE -ne 0) { throw "Python oracle failed" }

Write-Host "=== ALL LIQUITSUGI-A001 GATES PASSED ==="
