# Build, Unit-Test, Dual-Run Confirmation & Independent Python Oracle for palindromia-a002 (V2 & V3)
$ErrorActionPreference = "Stop"
$out = "C:\orraea-odin-target\palindromia-a002"
New-Item -ItemType Directory -Force $out | Out-Null

Write-Host "=== 1. Odin Unit Tests (8/8 V2+V3 suite) ==="
odin test "$PSScriptRoot\tests" -out:"$out\p2_test.exe" -o:speed
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 2. Build Confirmation CLI ==="
odin build "$PSScriptRoot\cli" -out:"$out\pal_a002_confirm.exe" -o:speed
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 3. Dual-Run Deterministic Confirmation (run1 == run2) ==="
& "$out\pal_a002_confirm.exe" "$out\palindromia_a002_run1.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$out\pal_a002_confirm.exe" "$out\palindromia_a002_run2.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 4. Independent Python Oracle + Hygiene + Predecessor Custody + Dual-Run SHA-256 ==="
python "$PSScriptRoot\oracles\check_pal_a002.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
