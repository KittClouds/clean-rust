$ErrorActionPreference = "Stop"

$RepoRoot = "C:\code land\clean-rust"
$Orraea   = "$RepoRoot\Orraea-Odin"
$PkgDir   = "$Orraea\mallabor-a003"
$Target   = "C:\orraea-odin-target\mallabor-a003"
$Exe      = "$Target\mallabor_a003.exe"
$Odin     = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Kitsune  = "$Orraea\kitsune-fst\src"
$AttDir   = "$PkgDir\attempts\a003"

New-Item -ItemType Directory -Force -Path $Target | Out-Null
New-Item -ItemType Directory -Force -Path $AttDir | Out-Null

Write-Host "=== [1/7] Hygiene Audit (ML3-G0) ==="
$srcFiles = @(Get-ChildItem -Path "$PkgDir\src","$PkgDir\cli_a003" -Filter "*.odin" -File)
$floatHits = 0; $doHits = 0; $brightHits = 0; $sigmaHits = 0; $sibHits = 0; $ocHits = 0
foreach ($f in $srcFiles) {
    $txt = Get-Content -Path $f.FullName -Raw
    $floatHits  += ([regex]::Matches($txt, '\b(f16|f32|f64|float|complex32|complex64|complex128)\b')).Count
    $doHits     += ([regex]::Matches($txt, '\bdo\b')).Count
    $brightHits += ([regex]::Matches($txt, '\b(bright_eye|fold_eye|horizon_eye|wavefront_eye|dialectic_eye|orraea-eyes)\b')).Count
    $sigmaHits  += ([regex]::Matches($txt, '\b(glasswing|chronospindle|reality-sigma|phantomwing|spectre|bolmo_zf)\b')).Count
    $ocHits     += ([regex]::Matches($txt, 'Ocellus_Receipt')).Count
}
Write-Host "HYGIENE float=$floatHits do=$doHits bright=$brightHits sigma=$sigmaHits ocellus=$ocHits"
if ($floatHits -gt 0 -or $doHits -gt 0 -or $brightHits -gt 0 -or $sigmaHits -gt 0 -or $ocHits -gt 0) {
    throw "HYGIENE FAIL"
}

Write-Host "=== [2/7] Compile mallabor_a003.exe (-o:speed -microarch:native -vet) ==="
& $Odin build "$PkgDir\cli_a003" "-collection:kitsune=$Kitsune" "-out:$Exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "ODIN BUILD FAILED ($LASTEXITCODE)" }

Write-Host "=== [3/7] 1T == 16T Spot Determinism Check (ML3-G1a) ==="
& $Exe --spot-1t-16t --out "$Target\spot"
if ($LASTEXITCODE -ne 0) { throw "SPOT 1T==16T FAILED ($LASTEXITCODE)" }

Write-Host "=== [4/7] Dual-Pass 16T Full Sweep (1,099,776 eps x 2 = RUN-01 vs RUN-02) ==="
$r1 = "$Target\run01"
$r2 = "$Target\run02"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $r1, $r2
& $Exe --all --threads 16 --out $r1 --summaries
if ($LASTEXITCODE -ne 0) { throw "RUN-01 FAILED ($LASTEXITCODE)" }
& $Exe --all --threads 16 --out $r2 --summaries
if ($LASTEXITCODE -ne 0) { throw "RUN-02 FAILED ($LASTEXITCODE)" }

$detFiles = @("ml3_b0.bin","ml3_b1.bin","ml3_b2.bin","ml3_b3.bin","ml3_b4.bin","ml3_b5.bin","ml3_b6.bin","B0-SUMMARY.json","B1-MOBIUS-TENSORS.json","B2-KNOB-ATLAS-SUMMARY.json","B3-BELL-AUTOPSY.json","B4-ANTIGONE-SCORECARD.json","B4-ANTIGONE-SCORECARD.csv","B5-PATH-ALGEBRA.json","B6-ECOLOGY-X8.json","EXEMPLAR-TRACES-32.json")
$detBad = 0
foreach ($fn in $detFiles) {
    $h1 = (Get-FileHash "$r1\$fn" -Algorithm SHA256).Hash.ToLower()
    $h2 = (Get-FileHash "$r2\$fn" -Algorithm SHA256).Hash.ToLower()
    if ($h1 -ne $h2) { Write-Host "DET_MISMATCH $fn $h1 != $h2"; $detBad++ }
    else { Write-Host "DET_OK $fn $h1" }
}
if ($detBad -gt 0) { throw "RUN-01 != RUN-02 ($detBad mismatches)" }

Write-Host "=== [5/7] Frozen Python B0 Parity (Pool(16), 32,768 eps) + Independent verify_ml3.py ==="
python -I -B "$PkgDir\py_oracle\verify_b0_parity.py" `
  --frozen-py-root "$Orraea\frozen-python" `
  --odin-bin "$r1\ml3_b0.bin" `
  --out-json "$AttDir\B0-PY-ODIN-PARITY.json"
if ($LASTEXITCODE -ne 0) { throw "B0 PY-ODIN PARITY FAILED ($LASTEXITCODE)" }

python -I -B "$PkgDir\py_oracle\verify_ml3.py" `
  --bin-dir $r1 `
  --out-json "$AttDir\ML3-VERIFY-REPORT.json"
if ($LASTEXITCODE -ne 0) { throw "VERIFY_ML3 FAILED ($LASTEXITCODE)" }

Write-Host "=== [6/7] Child-Process Cold-H Roundtrip (H=0,1,32) + Tamper Refusal (ML3-G4) ==="
$coldOk = $true
foreach ($hz in @(0, 1, 32)) {
    $cd = "$Target\cold_h$hz"
    & $Exe --cold-write $cd $hz
    if ($LASTEXITCODE -ne 0) { throw "COLD WRITE H=$hz FAILED" }
    & $Exe --cold-verify $cd $hz
    if ($LASTEXITCODE -ne 0) { throw "COLD VERIFY H=$hz FAILED" }
    & $Exe --cold-tamper $cd $hz
    if ($LASTEXITCODE -ne 0) { throw "COLD TAMPER H=$hz NOT CAUGHT" }
}
# Byte-flip refusal test on gen_0000.cold_H.bin (expect exit 4)
$cf = "$Target\cold_h32_flip"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $cf
Copy-Item -Recurse "$Target\cold_h32" $cf
$cb = [System.IO.File]::ReadAllBytes("$cf\gen_0000.cold_H.bin")
$cb[[int]($cb.Length / 2)] = $cb[[int]($cb.Length / 2)] -bxor 0xFF
[System.IO.File]::WriteAllBytes("$cf\gen_0000.cold_H.bin", $cb)
& $Exe --cold-verify $cf 32
if ($LASTEXITCODE -ne 4) { throw "COLD BYTE-FLIP EXPECTED exit=4, GOT $LASTEXITCODE" }
Write-Host "COLD_BYTE_FLIP_REFUSED exit=4 OK"

Write-Host "=== [7/7] Copy compact summaries into attempts/a003 (binaries stay in C:\orraea-odin-target) ==="
$copyNames = @("B0-SUMMARY.json","B1-MOBIUS-TENSORS.json","B2-KNOB-ATLAS-SUMMARY.json","B3-BELL-AUTOPSY.json","B4-ANTIGONE-SCORECARD.json","B4-ANTIGONE-SCORECARD.csv","B5-PATH-ALGEBRA.json","B6-ECOLOGY-X8.json","EXEMPLAR-TRACES-32.json","ML3-TIMING-SIDECAR.json")
foreach ($cn in $copyNames) {
    Copy-Item -Force "$r1\$cn" "$AttDir\$cn"
}
Write-Host "BUILD_AND_RUN_ML3_COMPLETE"
