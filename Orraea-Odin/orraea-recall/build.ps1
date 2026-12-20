param(
    [switch]$TestOnly,
    [switch]$BenchOnly
)

$ErrorActionPreference = "Stop"
$PkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $PkgDir
$TargetDir = "C:\orraea-recall-target"
if (!(Test-Path $TargetDir)) {
    New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
}

$OdinExe = "C:\Tools\Odin\dev-2026-12\odin.exe"
$LibPathFlag = '-extra-linker-flags:"/LIBPATH:C:\orraea-odin-target"'
$ColSlp = "-collection:kitsune_origin_slp=$RootDir\kitsune-origin-slp\src"
$ColFst = "-collection:kitsune=$RootDir\kitsune-fst\src"

if (-not $BenchOnly) {
    Write-Host "[orraea-recall] Running odin test (Gates R1-R5, bounds checks ON, -vet)..."
    & $OdinExe test "$PkgDir\src" `
        "-out:$TargetDir\orraea-recall-test.exe" `
        $ColSlp $ColFst $LibPathFlag `
        -o:speed -microarch:native -vet -vet-packages:orraea_recall
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}

if (-not $TestOnly) {
    Write-Host "[orraea-recall] Building Gate R6 bench executable..."
    & $OdinExe build "$PkgDir\bench" `
        "-out:$TargetDir\orraea-recall-bench.exe" `
        $ColSlp $ColFst $LibPathFlag `
        -o:speed -microarch:native -vet -vet-packages:orraea_recall
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}
