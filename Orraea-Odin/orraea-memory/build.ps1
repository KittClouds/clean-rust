param(
    [switch]$TestOnly,
    [switch]$BenchOnly
)

$ErrorActionPreference = "Stop"
$PkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$TargetDir = "C:\orraea-memory-target"
if (!(Test-Path $TargetDir)) {
    New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
}

$OdinExe = "C:\Tools\Odin\dev-2026-12\odin.exe"
$LibPathFlag = '-extra-linker-flags:"/LIBPATH:C:\orraea-odin-target"'

if (-not $BenchOnly) {
    Write-Host "[orraea-memory] Running odin test (Gates M1-M5, bounds checks ON, -vet)..."
    & $OdinExe test "$PkgDir\src" `
        "-out:$TargetDir\orraea-memory-test.exe" `
        $LibPathFlag `
        -o:speed -microarch:native -vet -vet-packages:orraea_memory
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}

if (-not $TestOnly) {
    Write-Host "[orraea-memory] Building bench executable..."
    & $OdinExe build "$PkgDir\bench" `
        "-out:$TargetDir\orraea-memory-bench.exe" `
        $LibPathFlag `
        -o:speed -microarch:native -vet -vet-packages:orraea_memory
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}
