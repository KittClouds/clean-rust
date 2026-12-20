param(
	[string]$TargetRoot = 'G:\orraea-odin-target\graph-render-v2-viewer',
	[string]$TestRoot = 'C:\orraea-odin-target\graph-render-v2-viewer'
)

$ErrorActionPreference = 'Stop'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$WgpuDll = 'C:\Tools\Odin\dev-2026-12\vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll'
$PackageRoot = Split-Path -Parent $PSScriptRoot
$ExeName = 'graph-render-v2-odin-viewer-r2.exe'

function Copy-IfChanged([string]$Source, [string]$Destination) {
	if (Test-Path -LiteralPath $Destination) {
		$sourceHash = (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash
		$destinationHash = (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash
		if ($sourceHash -eq $destinationHash) { return }
	}
	Copy-Item -LiteralPath $Source -Destination $Destination -Force
}

foreach ($path in @($Odin, $WgpuDll, (Join-Path $PackageRoot 'shaders\v2_cull_bricks.wgsl'), (Join-Path $PackageRoot 'shaders\v2_render_bricks.wgsl'))) {
	if (-not (Test-Path -LiteralPath $path)) { throw "Required viewer input not found: $path" }
}
if (-not (Test-Path -LiteralPath (Split-Path -Qualifier $TargetRoot))) {
	throw "Target drive is unavailable: $TargetRoot"
}

New-Item -ItemType Directory -Force -Path $TargetRoot, $TestRoot | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetRoot 'shaders'), (Join-Path $TestRoot 'shaders') | Out-Null
Copy-IfChanged $WgpuDll (Join-Path $TargetRoot 'wgpu_native.dll')
Copy-IfChanged $WgpuDll (Join-Path $TestRoot 'wgpu_native.dll')
Copy-IfChanged (Join-Path $PackageRoot 'shaders\v2_cull_bricks.wgsl') (Join-Path $TargetRoot 'shaders\v2_cull_bricks.wgsl')
Copy-IfChanged (Join-Path $PackageRoot 'shaders\v2_render_bricks.wgsl') (Join-Path $TargetRoot 'shaders\v2_render_bricks.wgsl')

Push-Location $PSScriptRoot
try {
	& $Odin build . "-out:$(Join-Path $TargetRoot $ExeName)" -o:speed -microarch:native -vet -vet-packages:graph_render_v2_viewer -define:WGPU_SHARED=true -subsystem:windows
	if ($LASTEXITCODE -ne 0) { throw "Odin viewer build failed with exit code $LASTEXITCODE" }
} finally {
	Pop-Location
}

Copy-IfChanged (Join-Path $TargetRoot $ExeName) (Join-Path $TestRoot $ExeName)
Copy-IfChanged (Join-Path $TargetRoot 'shaders\v2_cull_bricks.wgsl') (Join-Path $TestRoot 'shaders\v2_cull_bricks.wgsl')
Copy-IfChanged (Join-Path $TargetRoot 'shaders\v2_render_bricks.wgsl') (Join-Path $TestRoot 'shaders\v2_render_bricks.wgsl')

Write-Output "Built on G: $TargetRoot\$ExeName"
Write-Output "Copied for local launch: $TestRoot\$ExeName"
