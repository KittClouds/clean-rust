param(
    [switch]$TestOnly
)

$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$outDir = "C:\foundry-target"
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }

$pkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $pkgDir
$originSlp = Join-Path $root "kitsune-origin-slp\src"
$kitsuneFst = Join-Path $root "kitsune-fst\src"

$flags = @(
    "test", (Join-Path $pkgDir "src"),
    "-out:$outDir\foundry_search_test.exe",
    "-o:speed", "-microarch:native",
    "-vet", "-vet-packages:foundry_search",
    "-collection:kitsune_origin_slp=$originSlp",
    "-collection:kitsune=$kitsuneFst",
    "-extra-linker-flags:/LIBPATH:C:\orraea-odin-target"
)

& $odin @flags
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
