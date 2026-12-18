$ErrorActionPreference = "Stop"
$PkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $PkgDir
$TargetDir = "C:\foundry-target"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

$OdinExe = "C:\Tools\Odin\dev-2026-12\odin.exe"
$LibPathFlag = '-extra-linker-flags:"/LIBPATH:C:\orraea-odin-target"'
$ColSlp = "-collection:kitsune_origin_slp=$RootDir\kitsune-origin-slp\src"
$ColFst = "-collection:kitsune=$RootDir\kitsune-fst\src"

& $OdinExe test "$PkgDir\src" "-out:$TargetDir\foundry-catalog-test.exe" $ColSlp $ColFst $LibPathFlag -o:speed -microarch:native -vet -vet-packages:foundry_catalog
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
