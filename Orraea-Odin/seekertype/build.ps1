# SeekerType build: core, scene and backend tests (leak-tracked), then the app with the
# graph-render-v2 shaders and the wgpu runtime beside it. -Bench runs the editor bench
# (results/bench-*.json); -AtlasBench runs the backend + renderer bench (results/atlas-bench-*.json).
param(
	[string]$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe",
	[string]$Out = "C:\seekertype-target",
	[string]$Name = "seekertype.exe",
	[switch]$LiveLibrary,
	[switch]$Bench,
	[switch]$AtlasBench,
	[switch]$Run
)
# Odin writes test progress to stderr; PowerShell 5.1 would turn that into an error
# under "Stop", so failures are detected from exit codes instead.
$ErrorActionPreference = "Continue"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Push-Location $here
try {
	New-Item -ItemType Directory -Force $Out | Out-Null
	$flags = @("-o:speed", "-microarch:native", "-vet")

	# frozen ORRAEA packages are imported read-only; pharos-ingest needs the kitsune collections
	$oo = Split-Path -Parent $here
	$coll = @("-collection:kitsune=$oo\kitsune-fst\src", "-collection:kitsune_origin_slp=$oo\kitsune-origin-slp\src")
	$gpu = @("-define:WGPU_SHARED=true")
	# orraea-memory's store links SQLite 3.54.1 statically from the ORRAEA target dir
	$sql = @('-extra-linker-flags:/LIBPATH:C:\orraea-odin-target')

	& $Odin test core @flags "-vet-packages:seeker_core" "-out:$Out\core-tests.exe"
	if ($LASTEXITCODE -ne 0) { throw "core tests failed ($LASTEXITCODE)" }
	# the benches of the Tiles view, on the real tiles
	& $Odin test tiles @flags "-vet-packages:seeker_tiles" "-out:$Out\tiles-tests.exe"
	if ($LASTEXITCODE -ne 0) { throw "tiles tests failed ($LASTEXITCODE)" }
	& $Odin test scene @flags @gpu "-vet-packages:seeker_scene" "-out:$Out\scene-tests.exe"
	if ($LASTEXITCODE -ne 0) { throw "scene tests failed ($LASTEXITCODE)" }
	& $Odin test backend @flags @gpu @coll "-vet-packages:seeker_backend,seeker_scene" "-out:$Out\backend-tests.exe"
	if ($LASTEXITCODE -ne 0) { throw "backend tests failed ($LASTEXITCODE)" }
	# live crystals: NER, Jina and memory recall (skips itself when the crystals are absent)
	# the read-only Library client, against a stand-in adapter; -LiveLibrary also reads the real one
	& $Odin test library @flags "-vet-packages:seeker_library,seeker_child" "-define:LIBRARY_LIVE=$($LiveLibrary.ToString().ToLower())" "-out:$Out\library-tests.exe"
	if ($LASTEXITCODE -ne 0) { throw "library tests failed ($LASTEXITCODE)" }
	& $Odin test models @flags @coll @sql "-define:ODIN_TEST_THREADS=1" "-vet-packages:seeker_models" "-out:$Out\models-tests.exe"
	if ($LASTEXITCODE -ne 0) { throw "models tests failed ($LASTEXITCODE)" }

	& $Odin build app @flags @gpu @coll @sql "-vet-packages:main,seeker_core,seeker_gfx,seeker_scene,seeker_backend,seeker_models,seeker_library,seeker_child,seeker_tiles" "-subsystem:windows" "-out:$Out\$Name"
	if ($LASTEXITCODE -ne 0) { throw "app build failed ($LASTEXITCODE)" }
	New-Item -ItemType Directory -Force "$Out\shaders" | Out-Null
	Copy-Item "$oo\graph-render-v2\shaders\v2_cull_bricks.wgsl", "$oo\graph-render-v2\shaders\v2_render_bricks.wgsl" "$Out\shaders\" -Force
	$dll = Join-Path (Split-Path -Parent $Odin) "vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll"
	# an open SeekerType holds this file; an identical copy needs no replacing
	$have = "$Out\wgpu_native.dll"
	if (-not (Test-Path $have) -or (Get-FileHash $have).Hash -ne (Get-FileHash $dll).Hash) { Copy-Item $dll "$Out\" -Force }
	Write-Output "built $Out\$Name"

	if ($Bench) {
		$ws = Join-Path $Out "bench-ws"
		New-Item -ItemType Directory -Force $ws, (Join-Path $here "results") | Out-Null
		foreach ($n in 2000, 20000) {
			$json = Join-Path $here "results\bench-$n.json"
			$p = Start-Process -FilePath "$Out\$Name" -ArgumentList @("--workspace", "`"$ws`"", "--bench", "`"$json`"", "--bench-blocks", "$n") -PassThru -Wait
			if ($p.ExitCode -ne 0) { throw "bench $n failed ($($p.ExitCode))" }
			Write-Output "bench $n -> $json"
		}
	}
	if ($AtlasBench) {
		$ws = Join-Path $Out "atlas-bench-ws"
		New-Item -ItemType Directory -Force $ws, (Join-Path $here "results") | Out-Null
		foreach ($cfg in @(@(50, 40, "2k"), @(400, 50, "20k"))) {
			$json = Join-Path $here "results\atlas-bench-$($cfg[2]).json"
			$p = Start-Process -FilePath "$Out\$Name" -ArgumentList @("--workspace", "`"$ws`"", "--atlas-bench", "`"$json`"", "--atlas-notes", "$($cfg[0])", "--atlas-paras", "$($cfg[1])") -PassThru -Wait
			if ($p.ExitCode -ne 0) { throw "atlas bench $($cfg[2]) failed ($($p.ExitCode))" }
			Write-Output "atlas bench $($cfg[2]) -> $json"
		}
	}
	if ($Run) { Start-Process "$Out\$Name" }
} finally {
	Pop-Location
}
