# Tests of the three Foundry a002 packages. -Bench also runs the benchmark (see bench\bench.ps1).
param([switch]$Bench, [string]$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe")
$ErrorActionPreference = "Continue"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$out = "C:\foundry-target"
New-Item -ItemType Directory -Force $out | Out-Null
foreach ($p in "catalog", "syntax", "search") {
	& $Odin test "$root\foundry-$p-a002\src" "-out:$out\foundry_${p}_a002_test.exe" -o:speed -microarch:native -vet "-vet-packages:foundry_${p}_a002" `
		"-collection:kitsune_origin_slp=$root\kitsune-origin-slp\src" "-collection:kitsune=$root\kitsune-fst\src" "-extra-linker-flags:/LIBPATH:C:\orraea-odin-target"
	if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
if ($Bench) { & "$root\foundry-search-a002\bench\bench.ps1" -Which a002 }
