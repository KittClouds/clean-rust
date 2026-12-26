$ErrorActionPreference = "Stop"

$RepoRoot = "C:\code land\clean-rust"
$Orraea   = "$RepoRoot\Orraea-Odin"
$PkgDir   = "$Orraea\mallabor-a004"
$Target   = "C:\orraea-odin-target\mallabor-a004"
$Exe      = "$Target\mallabor_a004.exe"
$Odin     = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Kitsune  = "$Orraea\kitsune-fst\src"
$AttDir   = "$PkgDir\attempts\a004"

New-Item -ItemType Directory -Force -Path $Target | Out-Null
New-Item -ItemType Directory -Force -Path $AttDir | Out-Null

Write-Host "=== [1/6] Hygiene Audit (ML4-G0) ==="
$srcFiles = @(Get-ChildItem -Path "$PkgDir\src","$PkgDir\cli_a004" -Filter "*.odin" -File)
$floatHits = 0; $doHits = 0; $brightHits = 0; $sigmaHits = 0; $ocHits = 0
foreach ($f in $srcFiles) {
    $txt = Get-Content -Path $f.FullName -Raw
    $floatHits  += ([regex]::Matches($txt, '\b(f16|f32|f64|float|complex32|complex64|complex128)\b')).Count
    $doHits     += ([regex]::Matches($txt, '\bdo\b')).Count
    $brightHits += ([regex]::Matches($txt, '\b(bright_eye|fold_eye|horizon_eye|wavefront_eye|dialectic_eye|orraea-eyes)\b')).Count
    $sigmaHits  += ([regex]::Matches($txt, '\b(glasswing|chronospindle|reality-sigma|phantomwing|spectre|bolmo_zf)\b')).Count
    $ocHits     += ([regex]::Matches($txt, 'Ocellus_Receipt')).Count
}
Write-Host "HYGIENE float=$floatHits do=$doHits bright=$brightHits sigma=$sigmaHits ocellus=$ocHits"
if ($floatHits -gt 0 -or $doHits -gt 0 -or $brightHits -gt 0 -or $sigmaHits -gt 0 -or $ocHits -gt 0) { throw "HYGIENE FAIL" }

Write-Host "=== [2/6] Compile mallabor_a004.exe (-o:speed -microarch:native -vet) ==="
& $Odin build "$PkgDir\cli_a004" "-collection:kitsune=$Kitsune" "-out:$Exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "ODIN BUILD FAILED ($LASTEXITCODE)" }

Write-Host "=== [3/6] 1T == 16T Spot Check (ML4-G1a) ==="
& $Exe --spot-1t-16t --out "$Target\spot"
if ($LASTEXITCODE -ne 0) { throw "SPOT 1T==16T FAILED ($LASTEXITCODE)" }

Write-Host "=== [4/6] Dual-Pass 16T Full Sweep (794,112 eps x 2 = RUN-01 vs RUN-02) ==="
$r1 = "$Target\run01"
$r2 = "$Target\run02"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $r1, $r2
& $Exe --all --threads 16 --out $r1 --summaries
if ($LASTEXITCODE -ne 0) { throw "RUN-01 FAILED ($LASTEXITCODE)" }
& $Exe --all --threads 16 --out $r2 --summaries
if ($LASTEXITCODE -ne 0) { throw "RUN-02 FAILED ($LASTEXITCODE)" }

$detFiles = @("ml4_m1.bin","ml4_m2.bin","ml4_m3.bin","ml4_m4.bin","ml4_m5.bin","M1-MUSEUM.json","M2-CATHEDRAL-COMMONS.json","M3-ISONOMIA-SCORECARD.json","M3-ISONOMIA-SCORECARD.csv")
foreach ($fn in $detFiles) {
    $h1 = (Get-FileHash "$r1\$fn" -Algorithm SHA256).Hash.ToLower()
    $h2 = (Get-FileHash "$r2\$fn" -Algorithm SHA256).Hash.ToLower()
    if ($h1 -ne $h2) { throw "DET_MISMATCH $fn $h1 != $h2" }
    Write-Host "DET_OK $fn $h1"
}

Write-Host "=== [5/6] Independent verify_ml4.py (ML4-G3) ==="
python -I -B "$PkgDir\py_oracle\verify_ml4.py" --bin-dir $r1 --out-json "$AttDir\ML4-VERIFY-REPORT.json"
if ($LASTEXITCODE -ne 0) { throw "VERIFY_ML4 FAILED ($LASTEXITCODE)" }

Write-Host "=== [6/6] Cold-H Roundtrip (H=0,1,32) + Tamper & Byte-Flip Refusal (ML4-G4) ==="
foreach ($hz in @(0, 1, 32)) {
    $cd = "$Target\cold_h$hz"
    & $Exe --cold-write $cd $hz
    if ($LASTEXITCODE -ne 0) { throw "COLD WRITE H=$hz FAILED" }
    & $Exe --cold-verify $cd $hz
    if ($LASTEXITCODE -ne 0) { throw "COLD VERIFY H=$hz FAILED" }
    & $Exe --cold-tamper $cd $hz
    if ($LASTEXITCODE -ne 0) { throw "COLD TAMPER H=$hz NOT CAUGHT" }
}
$cf = "$Target\cold_h32_flip"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $cf
Copy-Item -Recurse "$Target\cold_h32" $cf
$cb = [System.IO.File]::ReadAllBytes("$cf\gen_0000.cold_H.bin")
$cb[[int]($cb.Length / 2)] = $cb[[int]($cb.Length / 2)] -bxor 0xFF
[System.IO.File]::WriteAllBytes("$cf\gen_0000.cold_H.bin", $cb)
& $Exe --cold-verify $cf 32
if ($LASTEXITCODE -ne 4) { throw "COLD BYTE-FLIP EXPECTED exit=4, GOT $LASTEXITCODE" }
Write-Host "COLD_BYTE_FLIP_REFUSED exit=4 OK"

foreach ($cn in @("M1-MUSEUM.json","M2-CATHEDRAL-COMMONS.json","M3-ISONOMIA-SCORECARD.json","M3-ISONOMIA-SCORECARD.csv","ML4-TIMING-SIDECAR.json")) {
    Copy-Item -Force "$r1\$cn" "$AttDir\$cn"
}
Write-Host "BUILD_AND_RUN_ML4_COMPLETE"
