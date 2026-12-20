param(
    [switch]$TestOnly
)

$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$pkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $pkgDir "..\..")).Path
$gTargetDir = "G:\cbwa-v2-target"
$cTestLink = "C:\cbwa-v2-target"
if (-not (Test-Path -LiteralPath $odin)) { throw "Pinned Odin compiler missing: $odin" }
if (-not (Test-Path -LiteralPath $gTargetDir)) { New-Item -ItemType Directory -Force -Path $gTargetDir | Out-Null }
if (-not (Test-Path -LiteralPath $cTestLink)) {
    New-Item -ItemType Junction -Path $cTestLink -Target $gTargetDir | Out-Null
} else {
    $link = Get-Item -Force -LiteralPath $cTestLink
    if ($link.LinkType -ne "Junction" -or (Resolve-Path $link.Target).Path -ne (Resolve-Path $gTargetDir).Path) {
        throw "Expected $cTestLink to be a junction to $gTargetDir; refusing to compile elsewhere."
    }
}

$collection = "-collection:kitsune=$(Join-Path $repoRoot 'Orraea-Odin\kitsune-fst\src')"
$testArgs = @(
    "test", (Join-Path $pkgDir "src"),
    "-out:$cTestLink\cbwa_v2_test_a006.exe",
    "-o:speed", "-microarch:native",
    "-define:ODIN_TEST_RANDOM_SEED=20261218",
    "-vet", "-vet-packages:cbwa_v2",
    $collection
)

Push-Location $repoRoot
try {
    & $odin @testArgs
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    if ($TestOnly) { return }

    & $odin build (Join-Path $pkgDir "bench\rent_bench.odin") -file `
        "-out:$gTargetDir\cbwa_v2_rent_bench_a006.exe" `
        -o:speed -microarch:native -vet -vet-packages:cbwa_v2 $collection
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & "$gTargetDir\cbwa_v2_rent_bench_a006.exe"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    & $odin build (Join-Path $pkgDir "bench\redteam.odin") -file `
        "-out:$gTargetDir\cbwa_v2_redteam_a006.exe" `
        -o:speed -microarch:native -vet -vet-packages:cbwa_v2 $collection
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & "$gTargetDir\cbwa_v2_redteam_a006.exe"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    Pop-Location
}
