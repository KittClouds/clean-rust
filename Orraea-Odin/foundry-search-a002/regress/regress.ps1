# The regression tests against the original Foundry (-Which orig, expected to fail) or the a002 copies.
param([ValidateSet("orig", "a002")][string]$Which = "a002", [string]$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe")
$ErrorActionPreference = "Continue"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent (Split-Path -Parent $here)
$s = if ($Which -eq "a002") { "-a002" } else { "" }
New-Item -ItemType Directory -Force "C:\foundry-target" | Out-Null
& $Odin test $here "-out:C:\foundry-target\foundry_regress_$Which.exe" -o:speed -microarch:native `
	"-collection:fcat=$root\foundry-catalog$s" "-collection:fsyn=$root\foundry-syntax$s" "-collection:fsea=$root\foundry-search$s" `
	"-collection:kitsune_origin_slp=$root\kitsune-origin-slp\src" "-collection:kitsune=$root\kitsune-fst\src" "-extra-linker-flags:/LIBPATH:C:\orraea-odin-target"
exit $LASTEXITCODE
