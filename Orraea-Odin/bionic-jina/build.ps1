param(
	[string]$TargetRoot = 'C:\bionic-jina-target'
)

$ErrorActionPreference = 'Stop'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'

if (-not (Test-Path -LiteralPath $Odin)) {
	throw "Pinned Odin compiler not found: $Odin"
}

New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# Compile PTX 8.7 (sm_86) if kernels.cu is newer than bionic_jina.ptx
$CuPath = Join-Path $PSScriptRoot 'src\kernels.cu'
$PtxPath = Join-Path $PSScriptRoot 'src\bionic_jina.ptx'
if ((-not (Test-Path $PtxPath)) -or ((Get-Item $CuPath).LastWriteTimeUtc -gt (Get-Item $PtxPath).LastWriteTimeUtc)) {
	python (Join-Path $PSScriptRoot 'tools\pack_bjin01.py') --compile-ptx
	if ($LASTEXITCODE -ne 0) { throw "NVRTC compile failed with exit code $LASTEXITCODE" }
}

$RepoOdinRoot = Split-Path $PSScriptRoot -Parent
$VetPackages = '-vet-packages:kitsune_cuda,bionic_jina'

$BenchOutput = Join-Path $TargetRoot 'bionic-jina-bench.exe'
& $Odin build (Join-Path $PSScriptRoot 'bench') `
	"-out:$BenchOutput" `
	$VetPackages -microarch:native -o:speed
if ($LASTEXITCODE -ne 0) {
	throw "bionic-jina bench build failed with exit code $LASTEXITCODE"
}

foreach ($crystal in @('jina-v5-c6b-f16v.bjin01', 'jina-v5-c6b-q8v.bjin01')) {
	$cp = Join-Path $TargetRoot $crystal
	if (Test-Path -LiteralPath $cp) {
		& $BenchOutput stamp $cp
		if ($LASTEXITCODE -ne 0) { throw "Failed stamping $cp" }
	}
}

$TestOutput = Join-Path $TargetRoot 'bionic-jina-tests.exe'
& $Odin test (Join-Path $PSScriptRoot 'src') `
	"-out:$TestOutput" `
	$VetPackages -microarch:native -o:speed -keep-executable
if ($LASTEXITCODE -ne 0) {
	throw "bionic-jina tests failed with exit code $LASTEXITCODE"
}
