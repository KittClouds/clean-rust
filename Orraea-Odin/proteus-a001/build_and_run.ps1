$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\proteus-a001"
$orraea = "C:\code land\clean-rust\Orraea-Odin"
$outDir = "C:\orraea-odin-target\proteus-a001"
$spv    = Join-Path $outDir "spv\proteus_a001.spv"
$exe    = Join-Path $outDir "proteus_a001.exe"
$json   = Join-Path $outDir "proteus_a001_results.json"
New-Item -ItemType Directory -Force -Path (Split-Path $spv) | Out-Null

Write-Host "[1/4] Compiling & validating Vulkan 1.3 SPIR-V shader..."
& glslc --target-env=vulkan1.3 -O (Join-Path $srcDir "shaders\proteus_a001.comp") -o $spv
if ($LASTEXITCODE -ne 0) { throw "glslc failed" }
& spirv-val --target-env vulkan1.3 $spv
if ($LASTEXITCODE -ne 0) { throw "spirv-val failed" }

Write-Host "[2/4] Building proteus-a001 native Odin + Vulkan runner..."
$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", "-collection:kitsune=$(Join-Path $orraea 'kitsune-fst\src')")
& $Odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main,proteus_a001"
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

Write-Host "[3/4] Running PROTEUS-A001 (Crucible 2 Fang Descent + Crucible 1 8-Slab RTX 3080)..."
& $exe $spv $json | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run failed" }

Write-Host "[4/4] Clean-room Python 3 oracle + 95% Wilson CIs..."
& python (Join-Path $srcDir "oracles\verify_pr1.py") $json
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
