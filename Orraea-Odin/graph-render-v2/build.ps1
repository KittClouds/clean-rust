param(
	[string]$TargetRoot = 'C:\orraea-odin-target\graph-render-v2'
)

$ErrorActionPreference = 'Stop'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
if (-not (Test-Path -LiteralPath $Odin)) {
	throw "Pinned Odin compiler not found: $Odin"
}

New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null
$TestOutput = Join-Path $TargetRoot 'graph-render-v2-tests.exe'
$BenchOutput = Join-Path $TargetRoot 'graph-render-v2-smoke.exe'
$GeneratorOutput = Join-Path $TargetRoot 'graph-render-v2-gen100m.exe'
$WgpuDll = 'C:\Tools\Odin\dev-2026-12\vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll'
if (-not (Test-Path -LiteralPath $WgpuDll)) {
	throw "Pinned wgpu-native DLL not found: $WgpuDll"
}
Copy-Item -LiteralPath $WgpuDll -Destination (Join-Path $TargetRoot 'wgpu_native.dll') -Force

& $Odin test .\src "-out:$TestOutput" -o:speed -microarch:native -vet -vet-packages:graph_render_v2 -define:WGPU_SHARED=true -keep-executable
if ($LASTEXITCODE -ne 0) {
	throw "graph-render-v2 unit tests failed with exit code $LASTEXITCODE"
}

& $Odin build .\bench "-out:$BenchOutput" -o:speed -microarch:native -vet -vet-packages:graph_render_v2 -define:WGPU_SHARED=true
if ($LASTEXITCODE -ne 0) {
	throw "graph-render-v2 smoke build failed with exit code $LASTEXITCODE"
}

& $Odin build .\gen100m "-out:$GeneratorOutput" -o:speed -microarch:native -vet -vet-packages:graph_render_v2 -define:WGPU_SHARED=true
if ($LASTEXITCODE -ne 0) {
	throw "graph-render-v2 generator build failed with exit code $LASTEXITCODE"
}
