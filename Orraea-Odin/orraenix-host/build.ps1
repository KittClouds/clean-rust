param(
    [switch]$TestOnly,
    [string]$OutDir = "G:\orraenix-host-target"
)

$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }

$pkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $pkgDir
$originSlp = Join-Path $root "kitsune-origin-slp\src"
$kitsuneFst = Join-Path $root "kitsune-fst\src"

$flags = @(
    "test", (Join-Path $pkgDir "src"),
    "-out:$outDir\orraenix_host_test.exe",
    "-o:speed", "-microarch:native",
    "-vet", "-vet-packages:orraenix_host",
    "-collection:kitsune_origin_slp=$originSlp",
    "-collection:kitsune=$kitsuneFst",
    "-extra-linker-flags:/LIBPATH:C:\orraea-odin-target"
)

& $odin @flags
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if ($TestOnly) { exit 0 }

$buildFlags = @(
    "build", (Join-Path $pkgDir "server"),
    "-out:$outDir\orraenix_host_server.exe",
    "-o:speed", "-microarch:native",
    "-vet", "-vet-packages:orraenix_host",
    "-collection:kitsune_origin_slp=$originSlp",
    "-collection:kitsune=$kitsuneFst",
    "-extra-linker-flags:/LIBPATH:C:\orraea-odin-target"
)

& $odin @buildFlags
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
