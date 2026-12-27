$ErrorActionPreference = "Stop"

$Root = "C:\code land\clean-rust\Orraea-Odin\anyonica-a001"
$Target = "C:\orraea-odin-target\anyonica-a001"
New-Item -ItemType Directory -Force -Path $Target | Out-Null

Write-Host "=== 1. Odin Unit Tests (8/8 ANYONICA-A001 suite) ==="
odin test "$Root\tests" -out:"$Target\anyonica_a001_tests.exe"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 2. Build Confirmation CLI ==="
odin build "$Root\cli" -o:speed -out:"$Target\anyonica_a001_cli.exe"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 3. Dual-Run Deterministic Confirmation (run1 == run2) ==="
& "$Target\anyonica_a001_cli.exe" "$Target\anyonica_a001_run1.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$Target\anyonica_a001_cli.exe" "$Target\anyonica_a001_run2.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 4. Independent Python Oracle + Hygiene + Complex-QM Cross-Check + Dual-Run SHA-256 ==="
python -I -B "$Root\oracles\check_any_a001.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
