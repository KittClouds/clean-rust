$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\heph-mahoraga-a003"
$orraea = "C:\code land\clean-rust\Orraea-Odin"
$outDir = "C:\orraea-odin-target\heph-mahoraga-a003"
$spv    = Join-Path $outDir "spv\mahoraga_a003.spv"
$exe    = Join-Path $outDir "heph_mahoraga_a003.exe"
New-Item -ItemType Directory -Force -Path (Split-Path $spv) | Out-Null

$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
foreach ($f in (Get-ChildItem (Join-Path $srcDir "src") -Filter "*.odin")) {
    foreach ($ln in (Get-Content $f.FullName)) {
        $code = (($ln -replace "//.*$", "") -replace '"[^"]*"', '""')
        if ($code -match "\b(f16|f32|f64|float)\b") { $floatHits++ }
        if ($code -match "\bdo\b")                 { $doHits++ }
        if ($code -match "/")                      { $divHits++ }
        if ($code -match "%")                      { $modHits++ }
    }
}
foreach ($ln in (Get-Content (Join-Path $srcDir "shaders\mahoraga_a003.comp"))) {
    if (($ln -replace "//.*$", "") -match "\b(float|double|vec2|vec3|vec4|mat2|mat3|mat4)\b") { $floatHits++ }
}
Write-Host "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) { throw "Hygiene failed" }

& glslc --target-env=vulkan1.3 -O (Join-Path $srcDir "shaders\mahoraga_a003.comp") -o $spv
if ($LASTEXITCODE -ne 0) { throw "glslc failed" }
& spirv-val --target-env vulkan1.3 $spv
if ($LASTEXITCODE -ne 0) { throw "spirv-val failed" }

$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", "-collection:kitsune=$(Join-Path $orraea 'kitsune-fst\src')")

& $Odin test (Join-Path $srcDir "src") -out:(Join-Path $outDir "heph_mahoraga_a003_test.exe") @flags "-vet-packages:heph_mahoraga_a003"
if ($LASTEXITCODE -ne 0) { throw "odin test failed" }

& $Odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main"
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

& $exe --out-dir $outDir --spv $spv | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run failed" }

& python (Join-Path $srcDir "oracles\verify_mahoraga_a003.py") $outDir
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
