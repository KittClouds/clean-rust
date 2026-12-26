$ErrorActionPreference = "Stop"

$ATT    = "C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\r1-a001"
$SRC    = "$ATT\src"
$CLI    = "$ATT\cli"
$TESTS  = "$ATT\tests"
$OUT    = "C:\orraea-odin-target\pantheon\runs\r1-a001"
$RUN1   = "$OUT\run1"
$RUN2   = "$OUT\run2"
$EXE    = "$OUT\pantheon_r1_a001.exe"
$ORACLE = "$OUT\R1-ORACLE-REPORT.json"

New-Item -ItemType Directory -Force -Path $OUT, $RUN1, $RUN2 | Out-Null

Write-Host "=== [1/7] Hygiene & Black-Box Audit (src/*.odin) ==="
$floatHits = 0; $doHits = 0; $divHits = 0; $worldPeeks = 0
foreach ($f in (Get-ChildItem -Path $SRC -Filter "*.odin")) {
    foreach ($ln in (Get-Content $f.FullName)) {
        $code = ($ln -replace '//.*$','')
        if ($code -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { $floatHits++; Write-Host "FLOAT: $($f.Name): $ln" }
        if ($code -match '\bdo\b') { $doHits++; Write-Host "DO: $($f.Name): $ln" }
        if ($code -notmatch '^\s*import\b' -and $code -match '[/]') { $divHits++; Write-Host "DIV: $($f.Name): $ln" }
        if ($code -match '[%]') { $divHits++; Write-Host "MOD: $($f.Name): $ln" }
        if ($code -match 'echomantia/world') { $worldPeeks++; Write-Host "WORLD_PEEK: $($f.Name): $ln" }
    }
}
Write-Host "HYGIENE float=$floatHits do=$doHits src_divmod=$divHits world_peeks=$worldPeeks"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $worldPeeks -ne 0) { throw "HYGIENE_FAIL" }

Write-Host "=== [2/7] Odin Unit Tests (incl. 10,000 hot-call 0-alloc check) ==="
& odin test $TESTS -out:"$OUT\r1_tests.exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "ODIN_TEST_FAIL" }

Write-Host "=== [3/7] Compile pantheon_r1_a001.exe ==="
& odin build $CLI -out:$EXE -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "ODIN_BUILD_FAIL" }

Write-Host "=== [4/7] Dual-Pass RUN-01 == RUN-02 (Byte-Identical) ==="
& $EXE --out $RUN1 --bench
if ($LASTEXITCODE -ne 0) { throw "RUN1_FAIL" }
& $EXE --out $RUN2
if ($LASTEXITCODE -ne 0) { throw "RUN2_FAIL" }
$h1 = (Get-FileHash "$RUN1\r1_receipts.bin" -Algorithm SHA256).Hash.ToLower()
$h2 = (Get-FileHash "$RUN2\r1_receipts.bin" -Algorithm SHA256).Hash.ToLower()
Write-Host "RUN_HASHES run1=$h1 run2=$h2"
if ($h1 -ne $h2) { throw "RUN_MISMATCH" }

Write-Host "=== [5/7] Snapshot Verify + Byte-Flip Exit=4 Check ==="
& $EXE --verify-snapshot "$RUN1\r1_receipts.bin"
if ($LASTEXITCODE -ne 0) { throw "SNAP_VERIFY_FAIL" }
$flip = "$OUT\r1_receipts_flip.bin"
$bs = [System.IO.File]::ReadAllBytes("$RUN1\r1_receipts.bin")
$bs[40] = $bs[40] -bxor 0x80
[System.IO.File]::WriteAllBytes($flip, $bs)
& $EXE --verify-snapshot $flip
$frc = $LASTEXITCODE
Remove-Item -Force $flip
Write-Host "BYTE_FLIP_EXIT=$frc (expected 4)"
if ($frc -ne 4) { throw "BYTE_FLIP_WRONG_EXIT" }

Write-Host "=== [6/7] Clean-Room Python Oracle + Full Byte-Tamper Sweep ==="
& python -I -B "$ATT\oracles\verify_r1.py" $RUN1 $ORACLE
if ($LASTEXITCODE -ne 0) { throw "ORACLE_FAIL" }

Write-Host "=== [7/7] Donor Post-Hash Custody Check ==="
& python -I -B -c "
import json, hashlib, pathlib
snap = json.loads(pathlib.Path(r'$OUT\pre_donor_snapshot.json').read_text(encoding='utf-8'))
changed = 0
for ps, info in snap['files'].items():
    p = pathlib.Path(ps)
    if not p.exists() or hashlib.sha256(p.read_bytes()).hexdigest() != info['sha256']:
        changed += 1
        print('DONOR_CHANGED:', ps)
print('DONOR_CHECK count=%d changed=%d' % (len(snap['files']), changed))
assert changed == 0
"
if ($LASTEXITCODE -ne 0) { throw "DONOR_CUSTODY_FAIL" }

Write-Host "ALL_R1_BUILD_AND_VERIFY_OK"
