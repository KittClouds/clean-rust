$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\zenia-r1"
$tgtDir = "C:\orraea-odin-target\zenia-r1"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $tgtDir | Out-Null

Write-Host "=== 1. ZENIA-R1 HYGIENE WATCHDOG ==="
$files = Get-ChildItem -File "$srcDir\src\*.odin", "$srcDir\cli\*.odin"
$f_hits = 0; $do_hits = 0; $oc_hits = 0; $div_hits = 0
foreach ($f in $files) {
    $lines = Get-Content $f.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $ln = $lines[$i] -replace '//.*$',''
        if ($ln -match '\b(f16|f32|f64|float)\b') { Write-Host "FLOAT HIT $($f.Name):$($i+1): $ln"; $f_hits++ }
        if ($ln -match '\bdo\b') { Write-Host "DO HIT $($f.Name):$($i+1): $ln"; $do_hits++ }
        if ($ln -match '\bocellus_abi_v2\b|\bbright_eye\b') { Write-Host "FORBIDDEN HIT $($f.Name):$($i+1): $ln"; $oc_hits++ }
        if ($f.Name -notin @('zn1_cold_h.odin','main.odin')) {
            if ($ln -match '\s/\s' -and $ln -notmatch 'http://') { Write-Host "DIV HIT $($f.Name):$($i+1): $ln"; $div_hits++ }
            if ($ln -match '\s%\s') { Write-Host "MOD HIT $($f.Name):$($i+1): $ln"; $div_hits++ }
        }
    }
}
Write-Host "HYGIENE: float=$f_hits do=$do_hits forbidden=$oc_hits core_divmod=$div_hits"
if ($f_hits -ne 0 -or $do_hits -ne 0 -or $oc_hits -ne 0 -or $div_hits -ne 0) { exit 2 }

Write-Host "=== 2. ODIN TEST ==="
odin test "$srcDir\src" -collection:kitsune="$kitsune" -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:"$tgtDir\zn1_test.exe"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 3. ODIN BUILD ==="
$exe = "$tgtDir\zenia_r1_a001.exe"
odin build "$srcDir\cli" -collection:kitsune="$kitsune" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:$exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 4. 1T == 16T SPOT + DUAL-PASS RUN-01 == RUN-02 ==="
$r1 = "$tgtDir\run1"; $r2 = "$tgtDir\run2"; $rt1 = "$tgtDir\run_1t"
& $exe --all --threads 1 --out $rt1
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $exe --all --threads 16 --out $r1 --cold-verify
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $exe --all --threads 16 --out $r2 --cold-verify
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 5. COLD-H BYTE-FLIP (expect exit 4) ==="
& $exe --z0 --threads 1 --out $r1 --byte-flip
$flipExit = $LASTEXITCODE
Write-Host "BYTE_FLIP_EXIT=$flipExit"
if ($flipExit -ne 4) { exit 3 }

Write-Host "=== 6. SHA-256 BIT-EXACT DETERMINISM CHECK (1T==16T & RUN1==RUN2) ==="
python -I -B -c "
import hashlib, pathlib
def sha(p): return hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest()
for b in range(8):
    s_1t = sha(rf'$rt1\zn1_z{b}.bin')
    s_r1 = sha(rf'$r1\zn1_z{b}.bin')
    s_r2 = sha(rf'$r2\zn1_z{b}.bin')
    assert s_1t == s_r1 == s_r2, f'HASH MISMATCH z{b}: {s_1t} vs {s_r1} vs {s_r2}'
    print(f'  zn1_z{b}.bin EXACT (1T==16T==RUN2): {s_r1}')
assert sha(rf'$r1\ZN1-SUMMARY.json') == sha(rf'$r2\ZN1-SUMMARY.json')
print('ZN1_G1_DETERMINISM_ALL_EXACT=true')
"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host "ZN1_BUILD_AND_RUN_OK=true"
