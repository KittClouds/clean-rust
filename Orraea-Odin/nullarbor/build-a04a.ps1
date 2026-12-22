$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$outDir = "G:\nullarbor-target"
$artDir = "C:\code land\clean-rust\Orraea-Odin\nullarbor\attempts\nb-a04a"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $artDir | Out-Null

$pkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $pkgDir
$kitsuneFst = Join-Path $root "kitsune-fst\src"

Write-Host "=== Running Nullarbor NB-a04a unit tests (-vet, bounds ON, leak tracking) ==="
& $odin test (Join-Path $pkgDir "src") -out:"$outDir\nullarbor_a04a_test.exe" -o:speed -microarch:native -vet -vet-packages:nullarbor -collection:kitsune="$kitsuneFst"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== Building Nullarbor NB-a04a CLI ==="
& $odin build (Join-Path $pkgDir "cli_a04a") -out:"$outDir\nullarbor_a04a_cli.exe" -o:speed -microarch:native -vet -vet-packages:main -collection:kitsune="$kitsuneFst"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
