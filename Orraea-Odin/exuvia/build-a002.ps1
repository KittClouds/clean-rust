$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$outDir = "D:\exuvia-target"
$artDir = "C:\code land\clean-rust\Orraea-Odin\exuvia\attempts\a002"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $artDir | Out-Null

$pkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $pkgDir
$kitsuneFst = Join-Path $root "kitsune-fst\src"
$darkOcellus = Join-Path $root "orraea-eyes\dark_ocellus"

Write-Host "=== Running dark_ocellus thin adapter tests ==="
& $odin test $darkOcellus -out:"$outDir\dark_ocellus_test.exe" -o:speed -microarch:native -vet -vet-packages:dark_ocellus
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== Running EXUVIA a002 unit tests (full a001+a002 regression, -vet, bounds ON, leak tracking) ==="
& $odin test (Join-Path $pkgDir "src") -out:"$outDir\exuvia_a002_test.exe" -o:speed -microarch:native -vet -vet-packages:exuvia -collection:kitsune="$kitsuneFst"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== Building EXUVIA a002 CLI ==="
& $odin build (Join-Path $pkgDir "cli_a002") -out:"$outDir\exuvia_a002_cli.exe" -o:speed -microarch:native -vet -vet-packages:main -collection:kitsune="$kitsuneFst"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
