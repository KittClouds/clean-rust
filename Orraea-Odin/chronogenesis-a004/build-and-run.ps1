$ErrorActionPreference = "Stop"

$ROOT = "C:\code land\clean-rust\Orraea-Odin\chronogenesis-a004"
$OUT  = "C:\orraea-odin-target\chronogenesis\a004"
New-Item -ItemType Directory -Force -Path $OUT | Out-Null
New-Item -ItemType Directory -Force -Path "$OUT\run1" | Out-Null

Write-Host "=== 1. Static Arithmetic Hygiene Scan (src/*.odin + shaders/anamorphosis.comp) ==="
$files = @(Get-ChildItem "$ROOT\src\*.odin") + @(Get-Item "$ROOT\shaders\anamorphosis.comp")
$badFloat = 0; $badDo = 0; $badDiv = 0; $badMod = 0
foreach ($f in $files) {
    $lines = Get-Content $f.FullName
    foreach ($ln in $lines) {
        $code = ($ln -replace '//.*$','').Trim()
        if ($code.Length -eq 0) { continue }
        if ($code -match '\b(float|double|f16|f32|f64|half)\b') { $badFloat++; Write-Host "[FLOAT] $($f.Name): $code" }
        if ($f.Extension -eq ".odin" -and $code -match '\bdo\b') { $badDo++; Write-Host "[DO] $($f.Name): $code" }
        if ($code -match '(?<!/)/(?![/*])') {
            # Ignore string literals containing '/'
            $noStr = $code -replace '"[^"]*"',''
            if ($noStr -match '(?<!/)/(?![/*])') { $badDiv++; Write-Host "[DIV] $($f.Name): $code" }
        }
        if ($code -match '%') {
            $noStr = $code -replace '"[^"]*"',''
            if ($noStr -match '%') { $badMod++; Write-Host "[MOD] $($f.Name): $code" }
        }
    }
}
Write-Host "STATIC_SCAN floats=$badFloat do=$badDo div=$badDiv mod=$badMod"
if ($badFloat -gt 0 -or $badDo -gt 0 -or $badDiv -gt 0 -or $badMod -gt 0) {
    throw "Static arithmetic hygiene failed!"
}

Write-Host "=== 2. Compile & Validate Vulkan 1.3 Compute Shader ==="
& glslc --target-env=vulkan1.3 "$ROOT\shaders\anamorphosis.comp" -o "$OUT\anamorphosis.spv"
if ($LASTEXITCODE -ne 0) { throw "glslc failed!" }
& spirv-val --target-env vulkan1.3 "$OUT\anamorphosis.spv"
if ($LASTEXITCODE -ne 0) { throw "spirv-val failed!" }

Write-Host "=== 3. Run Pure-Integer Odin Unit Tests ==="
& odin test "$ROOT\src" -collection:kitsune="C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src" -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:"$OUT\ana_test.exe"
if ($LASTEXITCODE -ne 0) { throw "odin test failed!" }

Write-Host "=== 4. Build Hephaestus CLI Runner (bounds checks ON) ==="
& odin build "$ROOT\cli" -collection:kitsune="C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:"$OUT\ana_cli.exe"
if ($LASTEXITCODE -ne 0) { throw "odin build cli failed!" }

Write-Host "=== 5. Execute Run 1 (Stage A..F) ==="
& "$OUT\ana_cli.exe" --spv "$OUT\anamorphosis.spv" --out "$OUT\run1"
if ($LASTEXITCODE -ne 0) { throw "ana_cli run1 failed!" }
