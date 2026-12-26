$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\heph-mahoraga-a002"
$orraea = "C:\code land\clean-rust\Orraea-Odin"
$outDir = "C:\orraea-odin-target\heph-mahoraga-a002"
$spvDir = Join-Path $outDir "spv"
$spv    = Join-Path $spvDir "mahoraga_a002.spv"
$exe    = Join-Path $outDir "heph_mahoraga_a002.exe"

New-Item -ItemType Directory -Force -Path $spvDir | Out-Null

Write-Host "=== [1/5] Static Hygiene Scan (src/*.odin + GLSL: 0 float, 0 do, 0 div/mod in src) ==="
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
foreach ($ln in (Get-Content (Join-Path $srcDir "shaders\mahoraga_a002.comp"))) {
    $code = ($ln -replace "//.*$", "")
    if ($code -match "\b(float|double|vec2|vec3|vec4|dvec2|dvec3|dvec4|mat2|mat3|mat4|float16_t)\b") { $floatHits++ }
}
Write-Host "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) {
    throw "Static hygiene scan failed!"
}

Write-Host "=== [2/5] Compile & Validate Vulkan 1.3 SPIR-V Shader (glslc + spirv-val) ==="
$glslc = (Get-Command glslc -ErrorAction Stop).Source
$sval  = (Get-Command spirv-val -ErrorAction Stop).Source
& $glslc --target-env=vulkan1.3 -O (Join-Path $srcDir "shaders\mahoraga_a002.comp") -o $spv
if ($LASTEXITCODE -ne 0) { throw "glslc failed: $LASTEXITCODE" }
& $sval --target-env vulkan1.3 $spv
if ($LASTEXITCODE -ne 0) { throw "spirv-val failed: $LASTEXITCODE" }
Write-Host "SPV_OK bytes=$((Get-Item $spv).Length) sha256=$((Get-FileHash $spv -Algorithm SHA256).Hash.ToLower())"

$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", "-collection:kitsune=$(Join-Path $orraea 'kitsune-fst\src')")

Write-Host "=== [3/5] Unit Tests (bounds ON, strict vet on heph_mahoraga_a002) ==="
& $Odin test (Join-Path $srcDir "src") -out:(Join-Path $outDir "heph_mahoraga_a002_test.exe") @flags "-vet-packages:heph_mahoraga_a002"
if ($LASTEXITCODE -ne 0) { throw "odin test failed: $LASTEXITCODE" }

Write-Host "=== [4/5] Build & Run Repaired Hephaestus RTX 3080 Factorial (11.8M eps x 2 + CBWA v2.5) ==="
& $Odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main"
if ($LASTEXITCODE -ne 0) { throw "odin build failed: $LASTEXITCODE" }

& $exe --out-dir $outDir --spv $spv | Out-Host
if ($LASTEXITCODE -ne 0) { throw "heph_mahoraga_a002 run failed: $LASTEXITCODE" }

Write-Host "=== [5/5] Independent Python 3 Stdlib Oracle & Pareto Analyzer ==="
& python (Join-Path $srcDir "oracles\verify_mahoraga_a002.py") $outDir
if ($LASTEXITCODE -ne 0) { throw "Oracle failed: $LASTEXITCODE" }
