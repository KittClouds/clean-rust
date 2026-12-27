$ErrorActionPreference = "Stop"
$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Pkg  = "C:\code land\clean-rust\Orraea-Odin\mnemogenesis-a002"
$Out  = "C:\orraea-odin-target\mnemogenesis-a002"
$Kits = "-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $Out | Out-Null

Write-Host "=== 1. Odin Unit Tests (A002) ==="
& $Odin test "$Pkg\tests" $Kits -out:"$Out\mnemogenesis_a002_test.exe" -o:speed -microarch:native -vet -vet-packages:mnemogenesis_a002
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 2. Build Native CLI (A002) ==="
& $Odin build "$Pkg\cli" $Kits -out:"$Out\mnemogenesis_a002.exe" -o:speed -microarch:native -vet -vet-packages:mnemogenesis_a002
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 3. Dual-Run Deterministic Execution (A002) ==="
& "$Out\mnemogenesis_a002.exe" "$Out\mnemogenesis_a002_run1.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$Out\mnemogenesis_a002.exe" "$Out\mnemogenesis_a002_run2.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 4. Clean-Room Python Oracle & Custody Check (A002) ==="
python -I -B "$Pkg\oracles\verify_mnemogenesis_a002.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
