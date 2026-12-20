param(
	[string[]]$ArchivePaths = @(
		'C:\orraenix-data\graph-v2-lab\orraenix-live.phxg2',
		'C:\orraenix-data\graph-v2-lab\synth-100m.phxg2'
	),
	[string]$TargetRoot = 'C:\orraea-odin-target\graph-render-v2'
)

$ErrorActionPreference = 'Stop'
$Harness = Join-Path $PSScriptRoot '..\interop\rust-phxg2-compat\Cargo.toml'
$env:CARGO_TARGET_DIR = Join-Path $TargetRoot 'cargo-target'

Push-Location (Split-Path -Parent $Harness)
try {
	& cargo run --manifest-path $Harness --release --offline -- @ArchivePaths
	if ($LASTEXITCODE -ne 0) { throw "Rust GraphArchiveV2 compatibility check failed: $LASTEXITCODE" }
}
finally {
	Pop-Location
}
