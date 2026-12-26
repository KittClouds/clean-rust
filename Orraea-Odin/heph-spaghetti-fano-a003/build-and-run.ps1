$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\heph-spaghetti-fano-a003"
$orraea = "C:\code land\clean-rust\Orraea-Odin"
$outDir = "C:\orraea-odin-target\heph-spaghetti-fano-a003"
$spv    = Join-Path $outDir "spv\spaghetti_fano_a003.spv"
$exe    = Join-Path $outDir "heph_spaghetti_fano_a003.exe"
New-Item -ItemType Directory -Force -Path (Split-Path $spv) | Out-Null

& glslc --target-env=vulkan1.3 -O (Join-Path $srcDir "shaders\spaghetti_fano_a003.comp") -o $spv
if ($LASTEXITCODE -ne 0) { throw "glslc failed" }
& spirv-val --target-env vulkan1.3 $spv
if ($LASTEXITCODE -ne 0) { throw "spirv-val failed" }

$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", "-collection:kitsune=$(Join-Path $orraea 'kitsune-fst\src')")
& $Odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main"
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

& $exe --out-dir $outDir --spv $spv | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run failed" }

& python (Join-Path $srcDir "oracles\verify_sf3.py") $outDir
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
