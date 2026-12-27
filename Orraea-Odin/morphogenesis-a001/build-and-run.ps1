$ErrorActionPreference = "Stop"

$ROOT = "C:\code land\clean-rust\Orraea-Odin\morphogenesis-a001"
$OUT  = "C:\orraea-odin-target\morphogenesis\a001"
New-Item -ItemType Directory -Force -Path $OUT | Out-Null

Write-Host "=== 1. Static Arithmetic Hygiene Scan (src/*.odin) ==="
$files = @(Get-ChildItem "$ROOT\src\*.odin")
$badFloat = 0; $badDo = 0; $badDiv = 0; $badMod = 0
foreach ($f in $files) {
    $lines = Get-Content $f.FullName
    foreach ($ln in $lines) {
        $code = ($ln -replace '//.*$','').Trim()
        if ($code.Length -eq 0) { continue }
        if ($code -match '\b(float|double|f16|f32|f64|half)\b') { $badFloat++; Write-Host "[FLOAT] $($f.Name): $code" }
        if ($code -match '\bdo\b') { $badDo++; Write-Host "[DO] $($f.Name): $code" }
        $noStr = $code -replace '"[^"]*"',''
        if ($noStr -match '(?<!/)/(?![/*])') { $badDiv++; Write-Host "[DIV] $($f.Name): $code" }
        if ($noStr -match '%') { $badMod++; Write-Host "[MOD] $($f.Name): $code" }
    }
}
Write-Host "STATIC_SCAN floats=$badFloat do=$badDo div=$badDiv mod=$badMod"
if ($badFloat -gt 0 -or $badDo -gt 0 -or $badDiv -gt 0 -or $badMod -gt 0) {
    throw "Static arithmetic hygiene failed!"
}

Write-Host "=== 2. Odin Unit Tests (bounds checks ON, memory tracking ON) ==="
& odin test "$ROOT\tests" -collection:kitsune="C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src" -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:"$OUT\morph_test.exe"
if ($LASTEXITCODE -ne 0) { throw "odin test failed!" }

Write-Host "=== 3. Build Release CLI Runner (bounds checks ON) ==="
& odin build "$ROOT\cli" -collection:kitsune="C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:"$OUT\morph_cli.exe"
if ($LASTEXITCODE -ne 0) { throw "odin build cli failed!" }

Write-Host "=== 4. Execute DEV, VAL, and Dual SEALED Cohorts ==="
& "$OUT\morph_cli.exe" --cohort dev    --out "$OUT\dev"
& "$OUT\morph_cli.exe" --cohort val    --out "$OUT\val"
& "$OUT\morph_cli.exe" --cohort sealed --out "$OUT\sealed" --trace
& "$OUT\morph_cli.exe" --cohort sealed --out "$OUT\sealed_r2"

Write-Host "=== 5. Independent Python 3 Oracle ==="
& python "$ROOT\oracles\verify_morph.py" "$OUT\sealed\morph_results.json" "$ROOT\ORACLE-VERIFY.json"
