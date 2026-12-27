$ErrorActionPreference = "Stop"
$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Pkg  = "C:\code land\clean-rust\Orraea-Odin\mnemogenesis-a001"
$Out  = "C:\orraea-odin-target\mnemogenesis-a001"
$Kits = "-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $Out | Out-Null

Write-Host "=== 1. Odin Unit Tests ==="
& $Odin test "$Pkg\tests" $Kits -out:"$Out\mnemogenesis_test.exe" -o:speed -microarch:native -vet -vet-packages:mnemogenesis_a001
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 2. Build Native CLI ==="
& $Odin build "$Pkg\cli" $Kits -out:"$Out\mnemogenesis_a001.exe" -o:speed -microarch:native -vet -vet-packages:mnemogenesis_a001
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 3. Dual-Run Deterministic Execution ==="
& "$Out\mnemogenesis_a001.exe" "$Out\mnemogenesis_run1.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$Out\mnemogenesis_a001.exe" "$Out\mnemogenesis_run2.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 4. Clean-Room Python Oracle & Static Hygiene Scan ==="
python -I -B "$Pkg\oracles\verify_mnemogenesis.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
