$ErrorActionPreference = "Stop"

$pkg = "C:\code land\clean-rust\Orraea-Odin\aeon-forge-a003"
$art = "$pkg\attempts\a003"
$tgt = "G:\aeon-forge-a003-target"
$bin = "$tgt\aeon_forge_a003_cli.exe"
$log = "$art\BUILD-TEST-LOG.txt"
$det = "$art\DETERMINISM-CHECK.txt"

New-Item -ItemType Directory -Force -Path $art, $tgt, "$tgt\run1", "$tgt\run2" | Out-Null

"=== AEON-FORGE-a003 Build, Test & Determinism Log ===" | Set-Content -Path $log -Encoding UTF8
cmd /c "odin version >> `"$log`" 2>&1"

"`n=== 1. odin test src ===" | Add-Content -Path $log
cmd /c "odin test `"$pkg\src`" -o:speed -microarch:native -vet >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 80; throw "odin test failed" }

"`n=== 2. odin build cli_a003 ===" | Add-Content -Path $log
cmd /c "odin build `"$pkg\cli_a003`" -out:`"$bin`" -o:speed -microarch:native -vet >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 80; throw "odin build failed" }

"`n=== 3. Two-Pass Deterministic CLI Runs ===" | Add-Content -Path $log
cmd /c "`"$bin`" --out-dir `"$tgt\run1`" >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 40; throw "RUN-01 failed" }
cmd /c "`"$bin`" --out-dir `"$tgt\run2`" >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 40; throw "RUN-02 failed" }

$r1 = (Get-FileHash "$tgt\run1\AEON-FORGE-A003-RECEIPT.json" -Algorithm SHA256).Hash.ToLower()
$r2 = (Get-FileHash "$tgt\run2\AEON-FORGE-A003-RECEIPT.json" -Algorithm SHA256).Hash.ToLower()
if ($r1 -ne $r2) { throw "Determinism mismatch: $r1 vs $r2" }

@(
    "AEON-FORGE-A003-RECEIPT.json RUN-01=$r1",
    "AEON-FORGE-A003-RECEIPT.json RUN-02=$r2",
    "RECEIPT_MATCH=True"
) | Set-Content -Path $det -Encoding UTF8

Copy-Item "$tgt\run1\AEON-FORGE-A003-RECEIPT.json" "$art\AEON-FORGE-A003-RECEIPT.json" -Force
Copy-Item "$tgt\run1\AEON-FORGE-A003-TIMING-SIDECAR.json" "$art\AEON-FORGE-A003-TIMING-SIDECAR.json" -Force

Get-Content $log -Tail 35
Get-Content $det
