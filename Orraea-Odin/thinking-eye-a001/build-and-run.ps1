$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\thinking-eye-a001"
$orraea = "C:\code land\clean-rust\Orraea-Odin"
$outDir = "C:\orraea-odin-target\thinking-eye-a001"
$spv    = Join-Path $outDir "spv\thinking_eye_a001.spv"
$exe    = Join-Path $outDir "thinking_eye_a001.exe"
New-Item -ItemType Directory -Force -Path (Split-Path $spv) | Out-Null

& glslc --target-env=vulkan1.3 -O (Join-Path $srcDir "shaders\thinking_eye_a001.comp") -o $spv
if ($LASTEXITCODE -ne 0) { throw "glslc failed" }
& spirv-val --target-env vulkan1.3 $spv
if ($LASTEXITCODE -ne 0) { throw "spirv-val failed" }

$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", "-collection:kitsune=$(Join-Path $orraea 'kitsune-fst\src')")
& $Odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main"
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

& $exe --out-dir $outDir --spv $spv | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run failed" }

& python (Join-Path $srcDir "oracles\verify_te1.py") $outDir
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
