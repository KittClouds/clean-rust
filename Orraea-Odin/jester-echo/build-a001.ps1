$ErrorActionPreference = "Stop"

$pkg = "C:\code land\clean-rust\Orraea-Odin\jester-echo"
$art = "$pkg\attempts\a001"
$tgt = "G:\jester-echo-target"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
$bin = "$tgt\jester_echo_a001_cli.exe"
$log = "$art\BUILD-TEST-LOG.txt"
$det = "$art\DETERMINISM-CHECK.txt"

New-Item -ItemType Directory -Force -Path $art, $tgt, "$tgt\run1", "$tgt\run2", "$tgt\child_cold_h", "$tgt\child_cold_h_corrupt" | Out-Null

"=== JESTER-ECHO a001 Build, Test, 32-Restart Transplant & Child-Process Cold-H Log ===" | Set-Content -Path $log -Encoding UTF8
cmd /c "odin version >> `"$log`" 2>&1"

"`n=== 1. odin test src ===" | Add-Content -Path $log
cmd /c "odin test `"$pkg\src`" -o:speed -microarch:native -vet -collection:kitsune=`"$kitsune`" >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 80; throw "odin test failed" }

"`n=== 2. odin build cli_a001 ===" | Add-Content -Path $log
cmd /c "odin build `"$pkg\cli_a001`" -out:`"$bin`" -o:speed -microarch:native -vet -collection:kitsune=`"$kitsune`" >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 80; throw "odin build failed" }

"`n=== 3. Two-Pass Deterministic CLI Runs ===" | Add-Content -Path $log
cmd /c "`"$bin`" --out-dir `"$tgt\run1`" --cold-dir `"$tgt\cold1`" >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 40; throw "RUN-01 failed" }
cmd /c "`"$bin`" --out-dir `"$tgt\run2`" --cold-dir `"$tgt\cold2`" >> `"$log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content $log -Tail 40; throw "RUN-02 failed" }

$r1 = (Get-FileHash "$tgt\run1\JESTER-ECHO-A001-RECEIPT.json" -Algorithm SHA256).Hash.ToLower()
$r2 = (Get-FileHash "$tgt\run2\JESTER-ECHO-A001-RECEIPT.json" -Algorithm SHA256).Hash.ToLower()
$b1 = (Get-FileHash "$tgt\run1\JESTER-ECHO-A001-BETS-LEDGER.json" -Algorithm SHA256).Hash.ToLower()
$b2 = (Get-FileHash "$tgt\run2\JESTER-ECHO-A001-BETS-LEDGER.json" -Algorithm SHA256).Hash.ToLower()
$g1 = (Get-FileHash "$tgt\run1\gene.bin" -Algorithm SHA256).Hash.ToLower()
$g2 = (Get-FileHash "$tgt\run2\gene.bin" -Algorithm SHA256).Hash.ToLower()
$c1 = (Get-FileHash "$tgt\run1\cover.bin" -Algorithm SHA256).Hash.ToLower()
$c2 = (Get-FileHash "$tgt\run2\cover.bin" -Algorithm SHA256).Hash.ToLower()
if ($r1 -ne $r2 -or $b1 -ne $b2 -or $g1 -ne $g2 -or $c1 -ne $c2) { throw "Determinism mismatch!" }

"`n=== 4. 32 Real Separate Child-Process 4 B Gene Transplant Restarts ===" | Add-Content -Path $log
$tpTotalQ = 0
$tpTotalE = 0
for ($g = 0; $g -lt 32; $g++) {
    $line = cmd /c "`"$bin`" --transplant-gen $g `"$tgt\run1\gene.bin`" 2>&1"
    $ex = $LASTEXITCODE
    if ($ex -ne 0 -or $line -notmatch "queries=(\d+) steps=(\d+) errors=(\d+)") {
        "TRANSPLANT FAIL g=$g exit=$ex out=$line" | Add-Content -Path $log
        throw "transplant gen $g failed"
    }
    $tpTotalQ += [int]$Matches[1]
    $tpTotalE += [int]$Matches[3]
}
"TRANSPLANT_32_CHILDREN_OK total_queries=$tpTotalQ total_errors=$tpTotalE" | Add-Content -Path $log

"`n=== 5. Separate Child-Process Cold-H Write/Verify/Corrupt Check ===" | Add-Content -Path $log
$cw = cmd /c "`"$bin`" --cold-write `"$tgt\child_cold_h`" 2>&1"
$cwExit = $LASTEXITCODE
"CHILD_WRITE (exit=$cwExit): $cw" | Add-Content -Path $log
if ($cwExit -ne 0 -or $cw -notmatch "digest=([0-9a-f]{64})") { throw "child write failed" }
$expDig = $Matches[1]

$cv = cmd /c "`"$bin`" --cold-verify `"$tgt\child_cold_h`" $expDig 2>&1"
$cvExit = $LASTEXITCODE
"CHILD_VERIFY (exit=$cvExit): $cv" | Add-Content -Path $log
if ($cvExit -ne 0) { throw "child verify failed" }

Copy-Item "$tgt\child_cold_h\MANIFEST.active" "$tgt\child_cold_h_corrupt\MANIFEST.active" -Force
$rawBytes = [System.IO.File]::ReadAllBytes("$tgt\child_cold_h\gen_0000.cold_H.bin")
$trunc = New-Object byte[] ($rawBytes.Length - 37)
[Array]::Copy($rawBytes, 0, $trunc, 0, $trunc.Length)
[System.IO.File]::WriteAllBytes("$tgt\child_cold_h_corrupt\gen_0000.cold_H.bin", $trunc)

$ccv = cmd /c "`"$bin`" --cold-corrupt-verify `"$tgt\child_cold_h_corrupt`" 2>&1"
$ccvExit = $LASTEXITCODE
"CHILD_CORRUPT_VERIFY (exit=$ccvExit): $ccv" | Add-Content -Path $log
if ($ccvExit -ne 0) { throw "child corrupt check failed" }

@(
    "JESTER-ECHO-A001-RECEIPT.json RUN-01=$r1",
    "JESTER-ECHO-A001-RECEIPT.json RUN-02=$r2",
    "RECEIPT_MATCH=True",
    "JESTER-ECHO-A001-BETS-LEDGER.json RUN-01=$b1",
    "JESTER-ECHO-A001-BETS-LEDGER.json RUN-02=$b2",
    "BETS_LEDGER_MATCH=True",
    "GENE_BIN_MATCH=True GENE_SHA256=$g1",
    "COVER_BIN_MATCH=True COVER_SHA256=$c1",
    "TRANSPLANT_32_CHILDREN_EXITS_OK=True",
    "TRANSPLANT_32_TOTAL_QUERIES=$tpTotalQ",
    "TRANSPLANT_32_TOTAL_ERRORS=$tpTotalE",
    "CHILD_WRITE_EXIT=$cwExit",
    "CHILD_VERIFY_EXIT=$cvExit",
    "CHILD_CORRUPT_EXIT=$ccvExit",
    "CHILD_DIGEST=$expDig"
) | Set-Content -Path $det -Encoding UTF8

Copy-Item "$tgt\run1\JESTER-ECHO-A001-RECEIPT.json" "$art\JESTER-ECHO-A001-RECEIPT.json" -Force
Copy-Item "$tgt\run1\JESTER-ECHO-A001-BETS-LEDGER.json" "$art\JESTER-ECHO-A001-BETS-LEDGER.json" -Force
Copy-Item "$tgt\run1\JESTER-ECHO-A001-TIMING-SIDECAR.json" "$art\JESTER-ECHO-A001-TIMING-SIDECAR.json" -Force
Copy-Item "$tgt\run1\gene.bin" "$art\gene.bin" -Force
Copy-Item "$tgt\run1\cover.bin" "$art\cover.bin" -Force

Get-Content $log -Tail 30
Get-Content $det
