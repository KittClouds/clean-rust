$ErrorActionPreference = "Stop"

$Orraea = "C:\code land\clean-rust\Orraea-Odin"
$Root   = "$Orraea\tilewires-a003"
$Target = "C:\orraea-odin-target\tilewires-a003"
New-Item -ItemType Directory -Force -Path $Target | Out-Null

$KitsuneCol = "-collection:kitsune=$Orraea\kitsune-fst\src"

Write-Host "=== 1. Inherited Frozen V1 & V2 Regression Tests (Zero Clobbering!) ==="
odin test "$Orraea\tilewires\src" -out:"$Target\v1_reg.exe" $KitsuneCol
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
odin test "$Orraea\tilewires-a002\src" -out:"$Target\v2_reg.exe" $KitsuneCol
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 2. TileWires V3 Unit Tests (8/8 suite, strict vet on tilewires_a003) ==="
odin test "$Root\tests" -out:"$Target\tilewires_a003_tests.exe" $KitsuneCol -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -vet-packages:tilewires_a003
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 3. Build V3 Confirmation CLI (strict vet on tilewires_a003) ==="
odin build "$Root\cli" -o:speed -out:"$Target\tilewires_a003_cli.exe" $KitsuneCol -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -vet-packages:tilewires_a003
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 4. Dual-Run Deterministic Confirmation (run1 == run2) ==="
& "$Target\tilewires_a003_cli.exe" "$Target\tilewires_a003_run1.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$Target\tilewires_a003_cli.exe" "$Target\tilewires_a003_run2.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 5. Independent Python Oracle + 0/0/0/0/0 Hygiene + Donor Custody + Dual-Run SHA-256 ==="
python -I -B "$Root\oracles\verify_tw3.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
