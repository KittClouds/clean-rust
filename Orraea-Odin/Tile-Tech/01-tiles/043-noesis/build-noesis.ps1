$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\noesis"
$tgtDir = "C:\orraea-odin-target\noesis"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $tgtDir | Out-Null

Write-Host "=== 1. NOESIS HYGIENE WATCHDOG ==="
$files = Get-ChildItem -File "$srcDir\src\*.odin", "$srcDir\cli\*.odin"
$f_hits = 0; $do_hits = 0; $be_hits = 0; $div_hits = 0
foreach ($f in $files) {
    $lines = Get-Content $f.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $ln = $lines[$i] -replace '//.*$',''
        if ($ln -match '\b(f16|f32|f64|float)\b') { Write-Host "FLOAT HIT $($f.Name):$($i+1): $ln"; $f_hits++ }
        if ($ln -match '\bdo\b') { Write-Host "DO HIT $($f.Name):$($i+1): $ln"; $do_hits++ }
        if ($ln -match '\bbright_eye\b|\bocellus_abi_v2\b') { Write-Host "FORBIDDEN HIT $($f.Name):$($i+1): $ln"; $be_hits++ }
        if ($f.Name -notin @('noesis_cold_h.odin','main.odin')) {
            if ($ln -match '\s/\s' -and $ln -notmatch 'http://') { Write-Host "DIV HIT $($f.Name):$($i+1): $ln"; $div_hits++ }
            if ($ln -match '\s%\s') { Write-Host "MOD HIT $($f.Name):$($i+1): $ln"; $div_hits++ }
        }
    }
}
Write-Host "HYGIENE: float=$f_hits do=$do_hits forbidden=$be_hits core_divmod=$div_hits"
if ($f_hits -ne 0 -or $do_hits -ne 0 -or $be_hits -ne 0 -or $div_hits -ne 0) { exit 2 }

Write-Host "=== 2. ODIN TEST ==="
odin test "$srcDir\src" -collection:kitsune="$kitsune" -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:"$tgtDir\noesis_test.exe"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 3. ODIN BUILD ==="
$exe = "$tgtDir\noesis_a001.exe"
odin build "$srcDir\cli" -collection:kitsune="$kitsune" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:$exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 4. DUAL-PASS DETERMINISM RUN ==="
$r1 = "$tgtDir\run1"; $r2 = "$tgtDir\run2"
& $exe --out-dir $r1 --cold-dir "$r1\cold"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $exe --out-dir $r2 --cold-dir "$r2\cold"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 5. COLD-H BYTE-FLIP TAMPER CHECK (expect exit 4) ==="
& $exe --out-dir $r1 --cold-dir "$r1\cold" --byte-flip
$flipCode = $LASTEXITCODE
Write-Host "BYTE_FLIP_EXIT=$flipCode"
if ($flipCode -ne 4) { exit 3 }

Write-Host "=== 6. DETERMINISM HASH CHECK (exact semantic parity excluding wall-clock ns) ==="
python -I -B -c "
import json, pathlib
j1 = json.loads(pathlib.Path(r'$r1\noesis_run_raw.json').read_text(encoding='utf-8'))
j2 = json.loads(pathlib.Path(r'$r2\noesis_run_raw.json').read_text(encoding='utf-8'))
def strip_ns(x):
    if isinstance(x, dict):
        return {k: strip_ns(v) for k, v in x.items() if not k.endswith('_ns') and not k.startswith('ns_')}
    if isinstance(x, list):
        return [strip_ns(v) for v in x]
    return x
assert strip_ns(j1) == strip_ns(j2), 'DETERMINISM MISMATCH!'
print('DET_EXACT_MATCH=true')
print('DIGEST_H1=', j1['cold_h_digest'])
"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host "BUILD_AND_VERIFY_COMPLETE=true"
