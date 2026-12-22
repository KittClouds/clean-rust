$ErrorActionPreference = "Stop"

$pkg = "C:\code land\clean-rust\Orraea-Odin\jesternomics-a002"
$art = "$pkg\attempts\a002"
$tgt = "G:\jesternomics-a002-target"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
$bin = "$tgt\jesternomics_a002_cli.exe"
$log = "$art\BUILD-TEST-LOG.txt"
$det = "$art\DETERMINISM-CHECK.txt"

New-Item -ItemType Directory -Force -Path $art, $tgt, "$tgt\run1", "$tgt\run2", "$tgt\cold1", "$tgt\cold2", "$tgt\child_cold_h", "$tgt\child_corrupt" | Out-Null

"=== JESTERNOMICS-a002 Build, Test, Dual-Pass & Child Cold-H Log ===" | Set-Content -Path $log -Encoding UTF8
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

$files = @("JESTERNOMICS-A002-RECEIPT.json", "JESTERNOMICS-A002-HILLCLIMB-LOG.json", "JESTERNOMICS-A002-BETS-LEDGER.json")
$detLines = @()
foreach ($f in $files) {
    $h1 = (Get-FileHash "$tgt\run1\$f" -Algorithm SHA256).Hash.ToLower()
    $h2 = (Get-FileHash "$tgt\run2\$f" -Algorithm SHA256).Hash.ToLower()
    if ($h1 -ne $h2) { throw "Determinism mismatch on $f : $h1 vs $h2" }
    $detLines += "$f RUN-01=$h1"
    $detLines += "$f RUN-02=$h2"
    $detLines += "$($f)_MATCH=True"
    Copy-Item "$tgt\run1\$f" "$art\$f" -Force
}
Copy-Item "$tgt\run1\JESTERNOMICS-A002-TIMING-SIDECAR.json" "$art\JESTERNOMICS-A002-TIMING-SIDECAR.json" -Force

"`n=== 4. Separate Child-Process Cold-H Write/Verify/Corrupt ===" | Add-Content -Path $log
$cw = cmd /c "`"$bin`" --cold-write `"$tgt\child_cold_h`" 2>&1"
$cwExit = $LASTEXITCODE; "CHILD_WRITE (exit=$cwExit): $cw" | Add-Content -Path $log
if ($cwExit -ne 0 -or $cw -notmatch "digest=([0-9a-f]{64})") { throw "child write failed: $cw" }
$expDig = $Matches[1]

$cv = cmd /c "`"$bin`" --cold-verify `"$tgt\child_cold_h`" $expDig 2>&1"
$cvExit = $LASTEXITCODE; "CHILD_VERIFY (exit=$cvExit): $cv" | Add-Content -Path $log
if ($cvExit -ne 0) { throw "child verify failed: $cv" }

Copy-Item "$tgt\child_cold_h\MANIFEST.active" "$tgt\child_corrupt\MANIFEST.active" -Force
$rawBytes = [System.IO.File]::ReadAllBytes("$tgt\child_cold_h\gen_0000.cold_H.bin")
$trunc = New-Object byte[] ($rawBytes.Length - 37)
[Array]::Copy($rawBytes, 0, $trunc, 0, $trunc.Length)
[System.IO.File]::WriteAllBytes("$tgt\child_corrupt\gen_0000.cold_H.bin", $trunc)

$ccv = cmd /c "`"$bin`" --cold-corrupt-verify `"$tgt\child_corrupt`" 2>&1"
$ccvExit = $LASTEXITCODE; "CHILD_CORRUPT (exit=$ccvExit): $ccv" | Add-Content -Path $log
if ($ccvExit -ne 0) { throw "child corrupt failed: $ccv" }

$detLines += "CHILD_WRITE_EXIT=$cwExit"
$detLines += "CHILD_VERIFY_EXIT=$cvExit"
$detLines += "CHILD_CORRUPT_EXIT=$ccvExit"
$detLines += "CHILD_DIGEST=$expDig"
$detLines | Set-Content -Path $det -Encoding UTF8

Get-Content $log -Tail 40
Get-Content $det
