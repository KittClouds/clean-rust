param(
	[string]$Target = "world_probe",
	[switch]$Debug
)
# GR06 grimoire-trace-ad build. Odin dev-2026-12, bounds checks ON (default), -vet.
$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = Split-Path -Parent (Split-Path -Parent $root)
$coll = "-collection:kitsune=$repo\Orraea-Odin\kitsune-fst\src"
$gTarget = "G:\grimoire-trace-ad-target"
if (-not (Test-Path -LiteralPath $gTarget)) { New-Item -ItemType Directory -Force -Path $gTarget | Out-Null }
$out = "$gTarget\$Target.exe"
$src = Join-Path $root "bench\$Target.odin"
$opt = if ($Debug) { "-o:none" } else { "-o:speed" }
& $odin build $src -file "-out:$out" $opt -microarch:native -vet $coll
if ($LASTEXITCODE -ne 0) { throw "odin build failed ($Target)" }
Write-Host "built $out"
