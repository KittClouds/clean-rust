param(
	[string]$TargetRoot = 'C:\bionic-quant-target'
)

$ErrorActionPreference = 'Stop'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'

if (-not (Test-Path -LiteralPath $Odin)) {
	throw "Pinned Odin compiler not found: $Odin"
}

New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null
$TestOutput = Join-Path $TargetRoot 'bionic-quant-tests.exe'
$BenchOutput = Join-Path $TargetRoot 'bionic-quant-bench.exe'

& $Odin test .\bionic-quant\src `
	"-out:$TestOutput" `
	-microarch:native -keep-executable
if ($LASTEXITCODE -ne 0) {
	throw "BionicQuant tests failed with exit code $LASTEXITCODE"
}

& $Odin build .\bionic-quant\bench `
	"-out:$BenchOutput" `
	-microarch:native -o:speed
if ($LASTEXITCODE -ne 0) {
	throw "BionicQuant benchmark build failed with exit code $LASTEXITCODE"
}
