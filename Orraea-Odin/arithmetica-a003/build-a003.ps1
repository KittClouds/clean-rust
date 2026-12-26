param([string]$Target = "C:\orraea-odin-target\arithmetica-a003", [string]$Pkg = "C:\code land\clean-rust\Orraea-Odin\arithmetica-a003", [switch]$SkipOracle)
$ErrorActionPreference = "Stop"
$SRC     = "$Pkg\src"
$CLI     = "$Pkg\cli_a003"
$TARGET  = $Target
$EXE     = "$TARGET\arithmetica_a003.exe"
$RUN1    = "$TARGET\run1"
$RUN2    = "$TARGET\run2"
$PACK    = "$TARGET\arithmetica-a003-capsule-pack"
$FIX     = "$TARGET\fixture"
$ORACLE  = "$TARGET\A3-ORACLE-REPORT.json"
$KITSUNE = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $TARGET | Out-Null

Write-Host "=== [1/7] Hygiene Audit ==="
$allOdin = Get-ChildItem -Path $SRC, $CLI -Filter "*.odin"
$floatHits = 0; $doHits = 0; $ocHits = 0; $divHits = 0
foreach ($f in $allOdin) {
    $lines = Get-Content -Path $f.FullName
    $isHot = $f.Name -match '^a3_(p|s|l|d|m)_'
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
if ($floatHits -ne 0 -or $doHits -ne 0 -or $ocHits -ne 0 -or $divHits -ne 0) { throw "HYGIENE_FAIL" }

# implementation identity: SHA-256 over the hot sources, compiled into the executable
$hotFiles = Get-ChildItem -Path $SRC -Filter "a3_*.odin" | Where-Object { $_.Name -match '^a3_(p|s|l|d|m)_' } | Sort-Object Name
$cat = ""
foreach ($f in $hotFiles) { $cat += (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower() }
$sha = [System.Security.Cryptography.SHA256]::Create()
$SRC_SHA = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($cat))) -replace '-','').ToLower()
Write-Host "HOT_SRC_SHA=$SRC_SHA"

Write-Host "=== [2/7] Odin Unit Tests ==="
& odin test $SRC -out:"$TARGET\a3_tests.exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors "-collection:kitsune=$KITSUNE"
if ($LASTEXITCODE -ne 0) { throw "ODIN_TEST_FAIL" }

Write-Host "=== [3/7] Compile arithmetica_a003.exe ==="
& odin build $CLI -out:$EXE -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors "-define:A3_SRC_SHA=$SRC_SHA" "-collection:kitsune=$KITSUNE"
if ($LASTEXITCODE -ne 0) { throw "ODIN_BUILD_FAIL" }

Write-Host "=== [4/7] 1T == 16T Spot Check ==="
& $EXE --spot-1t-16t --fixture-dir $FIX
if ($LASTEXITCODE -ne 0) { throw "SPOT_1T_16T_FAIL" }

Write-Host "=== [5/7] RUN-01 == RUN-02 Dual Pass ==="
$sw1 = [System.Diagnostics.Stopwatch]::StartNew()
& $EXE --all --threads 16 --fixture-dir $FIX --out $RUN1
$sw1.Stop()
if ($LASTEXITCODE -ne 0) { throw "RUN1_FAIL" }
$sw2 = [System.Diagnostics.Stopwatch]::StartNew()
& $EXE --all --threads 16 --fixture-dir $FIX --out $RUN2
$sw2.Stop()
if ($LASTEXITCODE -ne 0) { throw "RUN2_FAIL" }
foreach ($fn in @("a3_p.bin","a3_s.bin","a3_l.bin","a3_d.bin","a3_m.bin","a3_d2.bin","a3_p_inputs.bin","a3_s_samples.bin","a3_p_detail.jsonl","a3_s_theorem.json","a3_l_fits.json","OPERATOR-EXECUTION-WITNESSES.json","A3-SUMMARY.json")) {
    $h1 = (Get-FileHash "$RUN1\$fn" -Algorithm SHA256).Hash.ToLower()
    $h2 = (Get-FileHash "$RUN2\$fn" -Algorithm SHA256).Hash.ToLower()
    if ($h1 -ne $h2) { throw "RUN_MISMATCH $fn $h1 != $h2" }
    Write-Host "  MATCH $fn $h1"
}
Write-Host ("WALL_MS run1={0:N2} run2={1:N2}" -f $sw1.Elapsed.TotalMilliseconds, $sw2.Elapsed.TotalMilliseconds)

Write-Host "=== [6/7] Cold-H Pack H=0/1/32 + Tamper ==="
foreach ($ht in @(0, 1, 32)) {
    $pdir = if ($ht -eq 0) { $PACK } else { "$TARGET\cold_h_$ht" }
    if (Test-Path $pdir) { Remove-Item -Recurse -Force $pdir }
    & $EXE --cold-write --cold-verify --h-tag $ht --pack-dir $pdir
    if ($LASTEXITCODE -ne 0) { throw "COLD_H_FAIL h=$ht" }
}
& $EXE --cold-tamper --h-tag 0 --pack-dir $PACK
if ($LASTEXITCODE -ne 0) { throw "COLD_TAMPER_FAIL" }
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

if (-not $SkipOracle) {
    Write-Host "=== [7/7] Python Oracle verify_ar3.py ==="
    & python -I -B "$Pkg\py_oracle\verify_ar3.py" $RUN1 $ORACLE
    if ($LASTEXITCODE -ne 0) { throw "ORACLE_FAIL" }
}
Write-Host "ALL_AR3_BUILD_AND_VERIFY_OK"
