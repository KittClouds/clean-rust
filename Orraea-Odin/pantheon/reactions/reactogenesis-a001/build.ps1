$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$root = "C:\code land\clean-rust\Orraea-Odin\pantheon\reactions\reactogenesis-a001"
$srcDir = Join-Path $root "src"
$tstDir = Join-Path $root "tests"
$outDir = "C:\orraea-odin-target\pantheon\runs\reactogenesis-a001"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"

if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$outExe = Join-Path $outDir "reactogenesis_a001.exe"

Write-Host "[BUILD] Compiling PANTHEON REACTOGENESIS-a001 -> $outExe"
& $odin build $srcDir `
    -out:$outExe `
    "-collection:kitsune=$kitsune" `
    -o:speed `
    -microarch:native `
    -vet `
    -vet-nil-deref `
    -vet-uninitialized `
    -warnings-as-errors

if ($LASTEXITCODE -ne 0) { throw "Odin build failed ($LASTEXITCODE)" }
$h = (Get-FileHash -Algorithm SHA256 $outExe).Hash.ToLower()
$sz = (Get-Item $outExe).Length
Write-Host "[BUILD] PASS: $outExe ($sz B, SHA-256 $h)"

Write-Host "[TEST] Running odin test on $tstDir"
& $odin test $tstDir "-collection:kitsune=$kitsune" -o:speed -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "Odin tests failed ($LASTEXITCODE)" }
