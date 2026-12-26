$ErrorActionPreference = "Stop"

$PKG    = "C:\code land\clean-rust\Orraea-Odin\arithmetica-a001"
$SRC    = "$PKG\src"
$CLI    = "$PKG\cli_a001"
$TARGET = "C:\orraea-odin-target\arithmetica-a001"
$EXE    = "$TARGET\arithmetica_a001.exe"
$RUN1   = "$TARGET\run1"
$RUN2   = "$TARGET\run2"
$PACK   = "$TARGET\arithmetica-capsule-pack"
$FIX    = "$TARGET\fixture"
$ORACLE = "$TARGET\AR1-ORACLE-REPORT.json"
$KITSUNE = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"

New-Item -ItemType Directory -Force -Path $TARGET | Out-Null

# ── 1. Hygiene scan (zero float, zero do, zero Ocellus_Receipt, zero `/` or `%` in block hot loops) ─
Write-Host "=== [1/7] Hygiene Audit ==="
$allOdin = Get-ChildItem -Path $SRC, $CLI -Filter "*.odin"
$floatHits = 0; $doHits = 0; $ocHits = 0; $divHits = 0
foreach ($f in $allOdin) {
    $lines = Get-Content -Path $f.FullName
    $isHot = $f.Name -in @("ar1_a1_a2_fib.odin","ar1_a3_a4_primes.odin","ar1_a5_a6_zeta.odin")
    foreach ($ln in $lines) {
        $code = ($ln -replace '//.*$','')
        if ($code -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { $floatHits++; Write-Host "FLOAT: $($f.Name): $ln" }
        if ($code -match '\bdo\b') { $doHits++; Write-Host "DO: $($f.Name): $ln" }
        if ($code -match 'Ocellus_Receipt') { $ocHits++; Write-Host "OCELLUS: $($f.Name): $ln" }
        if ($isHot -and $code -notmatch '^\s*import\b') {
            if ($code -match '[/]') { $divHits++; Write-Host "DIV: $($f.Name): $ln" }
            if ($code -match '[%]') { $divHits++; Write-Host "MOD: $($f.Name): $ln" }
        }
    }
}
Write-Host "HYGIENE float=$floatHits do=$doHits ocellus=$ocHits hot_divmod=$divHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $ocHits -ne 0 -or $divHits -ne 0) {
    throw "HYGIENE_FAIL"
}

# ── 2. Odin unit tests ──────────────────────────────────────────────────────
Write-Host "=== [2/7] Odin Unit Tests ==="
$testExe = "$TARGET\ar1_tests.exe"
& odin test $SRC -out:$testExe -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors "-collection:kitsune=$KITSUNE"
if ($LASTEXITCODE -ne 0) { throw "ODIN_TEST_FAIL" }

# ── 3. Compile release CLI ──────────────────────────────────────────────────
Write-Host "=== [3/7] Compile arithmetica_a001.exe ==="
& odin build $CLI -out:$EXE -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors "-collection:kitsune=$KITSUNE"
if ($LASTEXITCODE -ne 0) { throw "ODIN_BUILD_FAIL" }

# ── 4. 1T == 16T determinism spot pass ──────────────────────────────────────
Write-Host "=== [4/7] 1T == 16T Spot Check ==="
& $EXE --spot-1t-16t --fixture-dir $FIX
if ($LASTEXITCODE -ne 0) { throw "SPOT_1T_16T_FAIL" }

# ── 5. Dual-pass RUN-01 == RUN-02 SHA-256 ───────────────────────────────────
Write-Host "=== [5/7] RUN-01 == RUN-02 Dual Pass ==="
$sw1 = [System.Diagnostics.Stopwatch]::StartNew()
& $EXE --all --threads 16 --fixture-dir $FIX --out $RUN1 --summaries
$sw1.Stop()
if ($LASTEXITCODE -ne 0) { throw "RUN1_FAIL" }

$sw2 = [System.Diagnostics.Stopwatch]::StartNew()
& $EXE --all --threads 16 --fixture-dir $FIX --out $RUN2 --summaries
$sw2.Stop()
if ($LASTEXITCODE -ne 0) { throw "RUN2_FAIL" }

$files = @("ar1_a1.bin","ar1_a2.bin","ar1_a3.bin","ar1_a4.bin","ar1_a5.bin","ar1_a6.bin","AR1-SUMMARY.json")
foreach ($fn in $files) {
    $h1 = (Get-FileHash "$RUN1\$fn" -Algorithm SHA256).Hash.ToLower()
    $h2 = (Get-FileHash "$RUN2\$fn" -Algorithm SHA256).Hash.ToLower()
    if ($h1 -ne $h2) { throw "RUN_MISMATCH $fn $h1 != $h2" }
    Write-Host "  MATCH $fn $h1"
}
Write-Host ("WALL_MS run1={0:N2} run2={1:N2}" -f $sw1.Elapsed.TotalMilliseconds, $sw2.Elapsed.TotalMilliseconds)

# ── 6. Cold-H 0x00020500 H=0/1/32 + Tamper 3/3 + byte-flip exit=4 ──────────
Write-Host "=== [6/7] Cold-H Pack H=0/1/32 + Tamper ==="
foreach ($ht in @(0, 1, 32)) {
    $pdir = if ($ht -eq 0) { $PACK } else { "$TARGET\cold_h_$ht" }
    if (Test-Path $pdir) { Remove-Item -Recurse -Force $pdir }
    & $EXE --cold-write --cold-verify --h-tag $ht --pack-dir $pdir
    if ($LASTEXITCODE -ne 0) { throw "COLD_H_FAIL h=$ht" }
}
& $EXE --cold-tamper --h-tag 0 --pack-dir $PACK
if ($LASTEXITCODE -ne 0) { throw "COLD_TAMPER_FAIL" }

# Explicit CLI byte-flip exit=4 check on a temp copy (never mutate final $PACK!)
$flipDir = "$TARGET\cold_h_flip_test"
if (Test-Path $flipDir) { Remove-Item -Recurse -Force $flipDir }
Copy-Item -Recurse -Force $PACK $flipDir
$binPath = "$flipDir\gen_0000.cold_H.bin"
$bytes = [System.IO.File]::ReadAllBytes($binPath)
$bytes[[int]($bytes.Length / 2)] = $bytes[[int]($bytes.Length / 2)] -bxor 0xFF
[System.IO.File]::WriteAllBytes($binPath, $bytes)
& $EXE --cold-verify --h-tag 0 --pack-dir $flipDir
$flipRc = $LASTEXITCODE
Remove-Item -Recurse -Force $flipDir
Write-Host "BYTE_FLIP_EXIT=$flipRc (expected 4)"
if ($flipRc -ne 4) { throw "BYTE_FLIP_WRONG_EXIT $flipRc" }

# ── 7. Independent Python Oracle Verification ───────────────────────────────
Write-Host "=== [7/7] Python Oracle verify_ar1.py ==="
& python -I -B "$PKG\py_oracle\verify_ar1.py" $RUN1 $FIX $ORACLE
if ($LASTEXITCODE -ne 0) { throw "ORACLE_FAIL" }

Write-Host "ALL_BUILD_AND_VERIFY_OK"
