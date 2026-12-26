$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\ophione-r1\src"
$cliDir = "C:\code land\clean-rust\Orraea-Odin\ophione-r1\cli_a001"
$tgt    = "C:\orraea-odin-target\ophione-r1"
$exe    = Join-Path $tgt "ophione_r1_a001.exe"
$kit    = "-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $tgt | Out-Null

Write-Output "=== 1. HYGIENE WATCHDOG ==="
$f = 0; $d = 0; $b = 0; $dv = 0; $sig = 0
foreach ($file in (Get-ChildItem $srcDir -Filter "*.odin")) {
    foreach ($ln in (Get-Content $file.FullName)) {
        $c = (($ln -split "//")[0]) -replace '"[^"]*"', '""'
        if ($c -match "\b(f16|f32|f64|f16le|f32le|f64le)\b") { $f++ }
        if ($c -match "\bdo\b") { $d++ }
        if ($c -match "bright_eye|ocellus_abi_v2") { $b++ }
        if ($ln -match "reality_sigma_tile|bolmo_zf") { $sig++ }
        if ($file.Name -match "blocks_" -and $c -match "(?<![/\*])/(?![/\*=])|%(?!\s*[\)])") { $dv++ }
    }
}
Write-Output "OP1_HYGIENE float_hits=$f do_hits=$d bright_eye_hits=$b sigma_bolmo_imports=$sig core_divmod=$dv"
if ($f + $d + $b + $dv + $sig -ne 0) { throw "OP1 HYGIENE FAILED" }

Write-Output "=== 2. ODIN TEST ==="
odin test $srcDir $kit -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:(Join-Path $tgt "op1_test.exe")
if ($LASTEXITCODE -ne 0) { throw "odin test failed" }

Write-Output "=== 3. ODIN BUILD (bounds checks ON) ==="
odin build $cliDir $kit -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:$exe
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }
Write-Output ("EXE bytes=" + (Get-Item $exe).Length + " sha256=" + (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower())

Write-Output "=== 4. 1T == 16T SPOT CHECK ==="
& $exe --spot-1t-16t
if ($LASTEXITCODE -ne 0) { throw "spot failed" }

Write-Output "=== 5. DUAL-PASS FULL MATRIX (RUN-01 vs RUN-02) ==="
$r1 = Join-Path $tgt "run01"; $r2 = Join-Path $tgt "run02"
$frozen = Join-Path $tgt "ophione-r1-frozen-capsule"
& $exe --all --threads 16 --out $r1 --summaries --cold-export $frozen --cold-h 0
if ($LASTEXITCODE -ne 0) { throw "run01 failed" }
& $exe --all --threads 16 --out $r2 --summaries
if ($LASTEXITCODE -ne 0) { throw "run02 failed" }

$okAll = $true
0..7 | ForEach-Object {
    $f1 = Join-Path $r1 "op1_p$_.bin"; $f2 = Join-Path $r2 "op1_p$_.bin"
    $h1 = (Get-FileHash -Algorithm SHA256 $f1).Hash.ToLower()
    $h2 = (Get-FileHash -Algorithm SHA256 $f2).Hash.ToLower()
    $ok = ($h1 -eq $h2); if (-not $ok) { $okAll = $false }
    Write-Output "RUN_PARITY p$_ bytes=$((Get-Item $f1).Length) match=$ok sha=$h1"
}
if (-not $okAll) { throw "RUN-01 != RUN-02" }
$s1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 "OP1-SUMMARY.json")).Hash.ToLower()
$s2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 "OP1-SUMMARY.json")).Hash.ToLower()
Write-Output "SUMMARY_MATCH=$($s1 -eq $s2) sha=$s1"
if ($s1 -ne $s2) { throw "OP1-SUMMARY mismatch" }

Write-Output "=== 6. COLD-H H=0/1/32, 3/3 TAMPER & BYTE-FLIP EXIT=4 ==="
& $exe --cold-verify $frozen
if ($LASTEXITCODE -ne 0) { throw "cold H=0 failed" }
& $exe --cold-export (Join-Path $tgt "cold_h1") --cold-h 1
& $exe --cold-verify (Join-Path $tgt "cold_h1")
if ($LASTEXITCODE -ne 0) { throw "cold H=1 failed" }
& $exe --cold-export (Join-Path $tgt "cold_h32") --cold-h 32
& $exe --cold-verify (Join-Path $tgt "cold_h32")
if ($LASTEXITCODE -ne 0) { throw "cold H=32 failed" }
& $exe --cold-tamper $frozen
if ($LASTEXITCODE -ne 0) { throw "cold tamper 3/3 failed" }

$flip = Join-Path $tgt "cold_flip_test"
Remove-Item -Recurse -Force $flip -ErrorAction SilentlyContinue
Copy-Item -Recurse $frozen $flip
$bp = Join-Path $flip "gen_0000.cold_H.bin"
$bytes = [System.IO.File]::ReadAllBytes($bp)
$bytes[200] = $bytes[200] -bxor 0xFF
[System.IO.File]::WriteAllBytes($bp, $bytes)
& $exe --cold-verify $flip
$fc = $LASTEXITCODE
Write-Output "COLD_BYTE_FLIP_EXIT=$fc"
if ($fc -ne 4) { throw "Expected exit=4, got $fc" }
Write-Output "ALL_OP1_BUILD_AND_RUNTIME_GATES_PASSED"
