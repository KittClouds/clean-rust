$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\physis-a002"
$orraea = "C:\code land\clean-rust\Orraea-Odin"
$outDir = "C:\orraea-odin-target\physis-a002"
$spv    = Join-Path $outDir "spv\physis_a002.spv"
$exe    = Join-Path $outDir "physis_a002.exe"
$json   = Join-Path $outDir "physis_a002_results.json"
New-Item -ItemType Directory -Force -Path (Split-Path $spv) | Out-Null

Write-Host "[1/5] Static integer-hygiene scan on src/*.odin..."
$srcFiles  = Get-ChildItem (Join-Path $srcDir "src\*.odin")
$codeLines = $srcFiles | ForEach-Object { Get-Content $_.FullName } | ForEach-Object { $_ -replace '//.*$', '' }
$floatHits = ($codeLines | Select-String -Pattern '\bf32\b|\bf64\b' | Measure-Object).Count
$doHits    = ($codeLines | Select-String -Pattern '\bdo\b' | Measure-Object).Count
$divHits   = ($codeLines | Select-String -Pattern '[^/]/[^/*]' | Measure-Object).Count
$modHits   = ($codeLines | Select-String -Pattern '%' | Measure-Object).Count
Write-Host "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -gt 0 -or $doHits -gt 0 -or $divHits -gt 0 -or $modHits -gt 0) { throw "Static hygiene failed!" }

Write-Host "[2/5] Compiling & validating Vulkan 1.3 SPIR-V shader..."
& glslc --target-env=vulkan1.3 -O (Join-Path $srcDir "shaders\physis_a002.comp") -o $spv
if ($LASTEXITCODE -ne 0) { throw "glslc failed" }
& spirv-val --target-env vulkan1.3 $spv
if ($LASTEXITCODE -ne 0) { throw "spirv-val failed" }

Write-Host "[3/5] Building standalone physis-a002 native Odin + Vulkan runner..."
$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", "-collection:kitsune=$(Join-Path $orraea 'kitsune-fst\src')")
& $Odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main,physis_a002"
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

Write-Host "[4/5] Running PHYSIS-A002 (Crucible 1 Pure Gel Physics + Crucible 2 RTX 3080 Tissue Coupling)..."
& $exe $spv $json | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run failed" }

Write-Host "[5/5] Clean-room Python 3 oracle + 95% Wilson CIs..."
& python (Join-Path $srcDir "oracles\verify_ph2.py") $json
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
