param(
	[string]$TargetRoot = 'C:\crystallis-ner-target'
)

$ErrorActionPreference = 'Stop'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'

if (-not (Test-Path -LiteralPath $Odin)) {
	throw "Pinned Odin compiler not found: $Odin"
}

New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# Ensure NVRTC PTX is fresh if kernels.cu is newer than crystallis_ner.ptx
$CuPath = Join-Path $PSScriptRoot 'src\kernels.cu'
$PtxPath = Join-Path $PSScriptRoot 'src\crystallis_ner.ptx'
if ((-not (Test-Path $PtxPath)) -or ((Get-Item $CuPath).LastWriteTimeUtc -gt (Get-Item $PtxPath).LastWriteTimeUtc)) {
	python (Join-Path $PSScriptRoot 'tools\pack_grbin01.py') --compile-ptx
	if ($LASTEXITCODE -ne 0) { throw "NVRTC compile failed with exit code $LASTEXITCODE" }
}

$RepoOdinRoot = Split-Path $PSScriptRoot -Parent
$CollectionKitsune = "-collection:kitsune=$(Join-Path $RepoOdinRoot 'kitsune-fst\src')"
$CollectionSlp = "-collection:kitsune_origin_slp=$(Join-Path $RepoOdinRoot 'kitsune-origin-slp\src')"
$VetPackages = '-vet-packages:kitsune_cuda,crystallis_ner'

$BenchOutput = Join-Path $TargetRoot 'crystallis-ner-bench.exe'
& $Odin build (Join-Path $PSScriptRoot 'bench') `
	"-out:$BenchOutput" `
	$CollectionKitsune $CollectionSlp `
	$VetPackages -microarch:native -o:speed
if ($LASTEXITCODE -ne 0) {
	throw "Crystallis-NER benchmark build failed with exit code $LASTEXITCODE"
}

foreach ($crystal in @(
	'gliner25-small-fp16.grbin01',
	'gliner25-small-q8-q8v.grbin01',
	'diagnostic\gliner25-small-q4-f16v.grbin01',
	'diagnostic\gliner25-small-q4-q8v.grbin01'
)) {
	$cp = Join-Path $TargetRoot $crystal
	if (Test-Path -LiteralPath $cp) {
		& $BenchOutput stamp $cp
		if ($LASTEXITCODE -ne 0) { throw "Failed stamping $cp" }
	}
}

$CudaTestOutput = Join-Path $TargetRoot 'kitsune-cuda-tests.exe'
& $Odin test (Join-Path $RepoOdinRoot 'kitsune-cuda\src') `
	"-out:$CudaTestOutput" `
	-vet-packages:kitsune_cuda -microarch:native -keep-executable
if ($LASTEXITCODE -ne 0) {
	throw "Kitsune-CUDA tests failed with exit code $LASTEXITCODE"
}

$TestOutput = Join-Path $TargetRoot 'crystallis-ner-tests.exe'
& $Odin test (Join-Path $PSScriptRoot 'src') `
	"-out:$TestOutput" `
	$CollectionKitsune $CollectionSlp `
	$VetPackages -microarch:native -keep-executable
if ($LASTEXITCODE -ne 0) {
	throw "Crystallis-NER tests failed with exit code $LASTEXITCODE"
}
