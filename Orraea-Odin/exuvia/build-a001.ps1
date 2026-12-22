$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$outDir = "D:\exuvia-target"
$artDir = "C:\code land\clean-rust\Orraea-Odin\exuvia\attempts\a001"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $artDir | Out-Null

$pkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $pkgDir
$kitsuneFst = Join-Path $root "kitsune-fst\src"

Write-Host "=== Running EXUVIA a001 unit tests (-vet, bounds ON, leak tracking) ==="
& $odin test (Join-Path $pkgDir "src") -out:"$outDir\exuvia_a001_test.exe" -o:speed -microarch:native -vet -vet-packages:exuvia -collection:kitsune="$kitsuneFst"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== Building EXUVIA a001 CLI ==="
& $odin build (Join-Path $pkgDir "cli_a001") -out:"$outDir\exuvia_a001_cli.exe" -o:speed -microarch:native -vet -vet-packages:main -collection:kitsune="$kitsuneFst"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
