param(
    [switch]$Bench
)

$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$pkgRoot = $PSScriptRoot
$targetDir = "C:\syve-forge-target"
New-Item -ItemType Directory -Force -Path $targetDir | Out-Null

Push-Location $repoRoot
try {
    Write-Host "[1/3] Running syve-forge Gate F1 test suite (-o:speed -microarch:native -vet -vet-packages:syve_forge)..."
    & $odin test "$pkgRoot\src" -out:"$targetDir\syve-forge-tests.exe" -o:speed -microarch:native -vet -vet-packages:syve_forge
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "[2/3] Building autopsy and benchmark binaries..."
    & $odin build "$pkgRoot\bench\autopsy.odin" -file -out:"$targetDir\syve-forge-autopsy.exe" -o:speed -microarch:native
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    & $odin build "$pkgRoot\bench\main.odin" -file -out:"$targetDir\syve-forge-bench.exe" -o:speed -microarch:native `
        "-collection:kitsune=Orraea-Odin/kitsune-fst/src" `
        "-collection:kitsune_origin_slp=Orraea-Odin/kitsune-origin-slp/src"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    if ($Bench) {
        Write-Host "[3/3] Running quick F2/F3 smoke (10K bridge + F3 10K)..."
        & "$targetDir\syve-forge-bench.exe" f2_sweep bridge 10000
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        & "$targetDir\syve-forge-bench.exe" f3 10000
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    } else {
        Write-Host "[3/3] Build + Gate F1 tests succeeded."
    }
} finally {
    Pop-Location
}
