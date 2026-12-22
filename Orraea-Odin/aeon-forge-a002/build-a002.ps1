$ErrorActionPreference = "Stop"

$pkg = "C:\code land\clean-rust\Orraea-Odin\aeon-forge-a002"
$art = "$pkg\attempts\a002"
$tgt = "G:\aeon-forge-a002-target"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
$bin = "$tgt\aeon_forge_a002_cli.exe"
$log = "$art\BUILD-TEST-LOG.txt"
$det = "$art\DETERMINISM-CHECK.txt"

New-Item -ItemType Directory -Force -Path $art, $tgt, "$tgt\run1", "$tgt\run2", "$tgt\child_cold_h", "$tgt\child_corrupt", "$tgt\child_partial" | Out-Null

"=== AEON-FORGE-a002 Build, Test & Process-Severance Log ===" | Set-Content -Path $log -Encoding UTF8
cmd /c "odin version >> `"$log`" 2>&1"

"`n=== 1. odin test src ===" | Add-Content -Path $log
cmd /c "odin test `"$pkg\src`" -o:speed -microarch:native -vet -collection:kitsune=`"$kitsune`" >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 80; throw "odin test failed" }

"`n=== 2. odin build cli_a002 ===" | Add-Content -Path $log
cmd /c "odin build `"$pkg\cli_a002`" -out:`"$bin`" -o:speed -microarch:native -vet -collection:kitsune=`"$kitsune`" >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 80; throw "odin build failed" }

"`n=== 3. Two-Pass Deterministic CLI Runs ===" | Add-Content -Path $log
cmd /c "`"$bin`" --out-dir `"$tgt\run1`" --cold-dir `"$tgt\cold1`" >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 40; throw "RUN-01 failed" }
cmd /c "`"$bin`" --out-dir `"$tgt\run2`" --cold-dir `"$tgt\cold2`" >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 40; throw "RUN-02 failed" }

$r1 = (Get-FileHash "$tgt\run1\AEON-FORGE-A002-RECEIPT.json" -Algorithm SHA256).Hash.ToLower()
$r2 = (Get-FileHash "$tgt\run2\AEON-FORGE-A002-RECEIPT.json" -Algorithm SHA256).Hash.ToLower()
$b1 = (Get-FileHash "$tgt\run1\AEON-FORGE-A002-BETS-LEDGER.json" -Algorithm SHA256).Hash.ToLower()
$b2 = (Get-FileHash "$tgt\run2\AEON-FORGE-A002-BETS-LEDGER.json" -Algorithm SHA256).Hash.ToLower()
if ($r1 -ne $r2 -or $b1 -ne $b2) { throw "Determinism mismatch!" }

"`n=== 4. Separate Child-Process Cold-H Write/Verify/Corrupt/Stale/Partial ===" | Add-Content -Path $log
$cw = cmd /c "`"$bin`" --cold-write `"$tgt\child_cold_h`" 2>&1"
$cwExit = $LASTEXITCODE; "CHILD_WRITE (exit=$cwExit): $cw" | Add-Content -Path $log
if ($cwExit -ne 0 -or $cw -notmatch "digest=([0-9a-f]{64})") { throw "child write failed" }
$expDig = $Matches[1]

$cv = cmd /c "`"$bin`" --cold-verify `"$tgt\child_cold_h`" $expDig 2>&1"
$cvExit = $LASTEXITCODE; "CHILD_VERIFY (exit=$cvExit): $cv" | Add-Content -Path $log
if ($cvExit -ne 0) { throw "child verify failed" }

Copy-Item "$tgt\child_cold_h\MANIFEST.active" "$tgt\child_corrupt\MANIFEST.active" -Force
$rawBytes = [System.IO.File]::ReadAllBytes("$tgt\child_cold_h\gen_0000.cold_H.bin")
$trunc = New-Object byte[] ($rawBytes.Length - 37)
[Array]::Copy($rawBytes, 0, $trunc, 0, $trunc.Length)
[System.IO.File]::WriteAllBytes("$tgt\child_corrupt\gen_0000.cold_H.bin", $trunc)

$ccv = cmd /c "`"$bin`" --cold-corrupt-verify `"$tgt\child_corrupt`" 2>&1"
$ccvExit = $LASTEXITCODE; "CHILD_CORRUPT (exit=$ccvExit): $ccv" | Add-Content -Path $log
if ($ccvExit -ne 0) { throw "child corrupt failed" }

$csv = cmd /c "`"$bin`" --cold-stale-verify `"$tgt\child_cold_h`" 2>&1"
$csvExit = $LASTEXITCODE; "CHILD_STALE (exit=$csvExit): $csv" | Add-Content -Path $log
if ($csvExit -ne 0) { throw "child stale failed" }

# Partial: truncate MANIFEST.active? Actually just reuse corrupt-verify? No, verify with non-existent 6th macro via --cold-partial-verify on truncated header/records!
Copy-Item "$tgt\child_cold_h\*" "$tgt\child_partial\" -Force
$pBytes = [System.IO.File]::ReadAllBytes("$tgt\child_cold_h\gen_0000.cold_H.bin")
$pt = New-Object byte[] ([int]($pBytes.Length / 2))
[Array]::Copy($pBytes, 0, $pt, 0, $pt.Length)
[System.IO.File]::WriteAllBytes("$tgt\child_partial\gen_0000.cold_H.bin", $pt)
$cpv = cmd /c "`"$bin`" --cold-partial-verify `"$tgt\child_partial`" 2>&1"
$cpvExit = $LASTEXITCODE; "CHILD_PARTIAL (exit=$cpvExit): $cpv" | Add-Content -Path $log
if ($cpvExit -ne 0) { throw "child partial failed" }

@(
    "AEON-FORGE-A002-RECEIPT.json RUN-01=$r1",
    "AEON-FORGE-A002-RECEIPT.json RUN-02=$r2",
    "RECEIPT_MATCH=True",
    "AEON-FORGE-A002-BETS-LEDGER.json RUN-01=$b1",
    "AEON-FORGE-A002-BETS-LEDGER.json RUN-02=$b2",
    "BETS_LEDGER_MATCH=True",
    "CHILD_WRITE_EXIT=$cwExit",
    "CHILD_VERIFY_EXIT=$cvExit",
    "CHILD_CORRUPT_EXIT=$ccvExit",
    "CHILD_STALE_EXIT=$csvExit",
    "CHILD_PARTIAL_EXIT=$cpvExit",
    "CHILD_DIGEST=$expDig"
) | Set-Content -Path $det -Encoding UTF8

Copy-Item "$tgt\run1\AEON-FORGE-A002-RECEIPT.json" "$art\AEON-FORGE-A002-RECEIPT.json" -Force
Copy-Item "$tgt\run1\AEON-FORGE-A002-BETS-LEDGER.json" "$art\AEON-FORGE-A002-BETS-LEDGER.json" -Force
Copy-Item "$tgt\run1\AEON-FORGE-A002-TIMING-SIDECAR.json" "$art\AEON-FORGE-A002-TIMING-SIDECAR.json" -Force

Get-Content $log -Tail 35
Get-Content $det
