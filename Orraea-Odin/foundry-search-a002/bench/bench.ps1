# Benchmarks the Foundry on throwaway copies of source code (C:\foundry-target\bench).
#   .\bench.ps1 -Which orig|a002 -Sizes "100 1000 7000"
param(
	[ValidateSet("orig", "a002")][string]$Which = "a002",
	[string]$Sizes = "100 1000 7000",
	[int]$LimitMB = 6000,
	[string]$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
)
$ErrorActionPreference = "Continue"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent (Split-Path -Parent $here)
$s = if ($Which -eq "a002") { "-a002" } else { "" }
$out = "C:\foundry-target\bench"
New-Item -ItemType Directory -Force $out | Out-Null
$exe = "$out\foundry-bench-$Which.exe"
& $Odin build $here "-out:$exe" -o:speed -microarch:native `
	"-collection:fcat=$root\foundry-catalog$s" "-collection:fsyn=$root\foundry-syntax$s" "-collection:fsea=$root\foundry-search$s" `
	"-collection:kitsune_origin_slp=$root\kitsune-origin-slp\src" "-collection:kitsune=$root\kitsune-fst\src" `
	"-extra-linker-flags:/LIBPATH:C:\orraea-odin-target"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
foreach ($n in $Sizes.Split(" ")) {
	python -I "$here\prep.py" "$out\tree" $n
	if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
	& $exe "$out\tree" "$out\vault" "$Which, $n files" $LimitMB
}
