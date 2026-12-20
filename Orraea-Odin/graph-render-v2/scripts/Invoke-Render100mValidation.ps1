param(
	[switch]$RegenerateArchive,
	[string]$TargetRoot = 'C:\orraea-odin-target\graph-render-v2'
)

$ErrorActionPreference = 'Stop'
$PackageRoot = Split-Path -Parent $PSScriptRoot
$ArchivePath = 'C:\orraenix-data\graph-v2-lab\synth-100m.phxg2'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'

Push-Location $PackageRoot
try {
	& .\build.ps1 -TargetRoot $TargetRoot
	if ($LASTEXITCODE -ne 0) { throw "Odin build failed: $LASTEXITCODE" }

	if ($RegenerateArchive -or -not (Test-Path -LiteralPath $ArchivePath)) {
		& (Join-Path $TargetRoot 'graph-render-v2-gen100m.exe')
		if ($LASTEXITCODE -ne 0) { throw "100M PHXG2 generation failed: $LASTEXITCODE" }
	}

	& (Join-Path $TargetRoot 'graph-render-v2-smoke.exe')
	if ($LASTEXITCODE -ne 0) { throw "PHXG2/WGPU validation failed: $LASTEXITCODE" }

	$RustCompatPath = Join-Path $TargetRoot 'RUST-PHXG2-COMPAT-RECEIPT.txt'
	& (Join-Path $PSScriptRoot 'Test-RustPhxg2Compat.ps1') `
		-ArchivePaths @('C:\orraenix-data\graph-v2-lab\orraenix-live.phxg2', $ArchivePath) `
		-TargetRoot $TargetRoot | Tee-Object -FilePath $RustCompatPath
	if ($LASTEXITCODE -ne 0) { throw "Rust PHXG2 compatibility validation failed: $LASTEXITCODE" }

	$Artifacts = @(
		$ArchivePath,
		(Join-Path $TargetRoot 'RENDER-V2-100M-RECEIPT.json'),
		(Join-Path $TargetRoot 'RENDER-V2-100M-POSE-A-RECEIPT.json'),
		(Join-Path $TargetRoot 'RENDER-V2-100M-POSE-A.rgba'),
		(Join-Path $TargetRoot 'RENDER-V2-100M-POSE-B-RECEIPT.json'),
		(Join-Path $TargetRoot 'RENDER-V2-100M-POSE-B.rgba'),
		(Join-Path $TargetRoot 'RENDER-V2-100M-POSE-C-RECEIPT.json'),
		(Join-Path $TargetRoot 'RENDER-V2-100M-POSE-C.rgba'),
		$RustCompatPath,
		(Join-Path $PackageRoot 'shaders\v2_cull_bricks.wgsl'),
		(Join-Path $PackageRoot 'shaders\v2_render_bricks.wgsl'),
		(Join-Path $PackageRoot 'interop\rust-phxg2-compat\Cargo.toml'),
		(Join-Path $PackageRoot 'interop\rust-phxg2-compat\Cargo.lock'),
		(Join-Path $PackageRoot 'interop\rust-phxg2-compat\src\main.rs'),
		(Join-Path $PackageRoot 'docs\ENGINEERING-CLOSEOUT-2026-12-17.md')
	)
	$Lines = foreach ($Path in $Artifacts) {
		if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Missing validation artifact: $Path" }
		$Hash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
		"$Hash  $Path"
	}
	$ManifestPath = Join-Path $TargetRoot 'SHA256SUMS.txt'
	[System.IO.File]::WriteAllLines($ManifestPath, $Lines, [System.Text.UTF8Encoding]::new($false))
	$ReceiptHash = (Get-FileHash -LiteralPath (Join-Path $TargetRoot 'RENDER-V2-100M-RECEIPT.json') -Algorithm SHA256).Hash.ToLowerInvariant()
	[System.IO.File]::WriteAllText(
		(Join-Path $TargetRoot 'RENDER-V2-100M-RECEIPT.json.sha256'),
		"$ReceiptHash  RENDER-V2-100M-RECEIPT.json`n",
		[System.Text.UTF8Encoding]::new($false)
	)
	Get-Content -LiteralPath $ManifestPath
}
finally {
	Pop-Location
}
