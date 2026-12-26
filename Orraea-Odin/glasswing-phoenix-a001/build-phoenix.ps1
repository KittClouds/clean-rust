# Build, Unit-Test, Dual-Run Confirmation & Independent Python Oracle for glasswing-phoenix-a001
$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out  = "C:\orraea-odin-target\glasswing-phoenix-a001"
New-Item -ItemType Directory -Force $out | Out-Null

$cols = @(
    "-collection:kitsune=$repo\Orraea-Odin\kitsune-fst\src",
    "-collection:cbwa=$repo\Orraea-Odin\cbwa-v2\src",
    "-collection:mn=$repo\Orraea-Odin\mnemosyne-bc01\src"
)

Write-Host "=== 1. Odin Unit Tests (ABI + 4,000 zero-leakage + Vault V3 + Poly V3 + Retina64 V3 + Hier2 4-XOR) ==="
odin test "$PSScriptRoot\tests" @cols -out:"$out\phx_test.exe" -o:speed
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 2. Build Confirmation CLI ==="
odin build "$PSScriptRoot\cli" @cols -out:"$out\phoenix_confirm.exe" -o:speed
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 3. Dual-Run Untouched Confirmation (seeds 701..732 and 901..932) ==="
& "$out\phoenix_confirm.exe" "$out\phoenix_confirm_run1.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$out\phoenix_confirm.exe" "$out\phoenix_confirm_run2.json"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== 4. Independent Python Oracle + Static Hygiene + Dual-Run SHA-256 ==="
python "$PSScriptRoot\oracles\check_phoenix.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
