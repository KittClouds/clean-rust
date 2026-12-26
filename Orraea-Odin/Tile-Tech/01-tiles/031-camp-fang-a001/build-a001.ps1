$ErrorActionPreference = "Stop"

$RepoRoot = "C:\code land\clean-rust"
$Orraea   = "$RepoRoot\Orraea-Odin"
$PkgDir   = "$Orraea\camp-fang-a001"
$Target   = "C:\orraea-odin-target\camp-fang-a001"
$Exe      = "$Target\camp_fang_a001.exe"
$Odin     = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Kitsune  = "$Orraea\kitsune-fst\src"
$AttDir   = "$PkgDir\attempts\a001"
$FxBin    = "$Target\fixture\foreign_traces_q16.bin"
$FxKey    = "$Target\fixture\foreign_traces_key.json"
$SeedDir  = "$Target\tenaea-r1-seed-pack"

New-Item -ItemType Directory -Force -Path $Target | Out-Null
New-Item -ItemType Directory -Force -Path $AttDir | Out-Null

Write-Host "=== [1/7] Hygiene Audit (FG1-G0) ==="
$srcFiles = @(Get-ChildItem -Path "$PkgDir\src","$PkgDir\cli_a001" -Filter "*.odin" -File)
$floatHits = 0; $doHits = 0; $sibHits = 0; $ocHits = 0
foreach ($f in $srcFiles) {
    $txt = Get-Content -Path $f.FullName -Raw
    $floatHits += ([regex]::Matches($txt, '\b(f16|f32|f64|float|complex32|complex64|complex128)\b')).Count
    $doHits    += ([regex]::Matches($txt, '\bdo\b')).Count
    $sibHits   += ([regex]::Matches($txt, 'victy/tile_w[012]_')).Count
    $ocHits    += ([regex]::Matches($txt, 'Ocellus_Receipt')).Count
}
Write-Host "HYGIENE float=$floatHits do=$doHits sibling_tile_imports=$sibHits ocellus=$ocHits"
if ($floatHits -gt 0 -or $doHits -gt 0 -or $sibHits -gt 0 -or $ocHits -gt 0) { throw "HYGIENE FAIL" }

Write-Host "=== [2/7] Compile camp_fang_a001.exe (-o:speed -microarch:native -vet) ==="
& $Odin build "$PkgDir\cli_a001" "-collection:kitsune=$Kitsune" "-out:$Exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "ODIN BUILD FAILED ($LASTEXITCODE)" }

Write-Host "=== [3/7] 1T == 16T Spot Check (FG1-G1a) ==="
& $Exe --spot-1t-16t --fixture $FxBin
if ($LASTEXITCODE -ne 0) { throw "SPOT 1T==16T FAILED ($LASTEXITCODE)" }

Write-Host "=== [4/7] Dual-Pass 16T Full Sweep (141,312 eps x 2 = RUN-01 vs RUN-02) ==="
$r1 = "$Target\run01"
$r2 = "$Target\run02"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $r1, $r2, $SeedDir
& $Exe --all --threads 16 --fixture $FxBin --out $r1 --summaries --seed-dir $SeedDir
if ($LASTEXITCODE -ne 0) { throw "RUN-01 FAILED ($LASTEXITCODE)" }
& $Exe --all --threads 16 --fixture $FxBin --out $r2 --summaries
if ($LASTEXITCODE -ne 0) { throw "RUN-02 FAILED ($LASTEXITCODE)" }

$detFiles = @("fg1_f0.bin","fg1_f1.bin","fg1_f2.bin","fg1_f3.bin","fg1_f4.bin","F0-MIRROR.json","F1-TERRARIUM.json","F2-SEAMS.json","F3-COPYWHEEL.json","F4-FACULTY.json")
foreach ($fn in $detFiles) {
    $h1 = (Get-FileHash "$r1\$fn" -Algorithm SHA256).Hash.ToLower()
    $h2 = (Get-FileHash "$r2\$fn" -Algorithm SHA256).Hash.ToLower()
    if ($h1 -ne $h2) { throw "DET_MISMATCH $fn $h1 != $h2" }
    Write-Host "DET_OK $fn $h1"
}

Write-Host "=== [5/7] Frozen-Python F0 Parity (0/16,384) (FG1-G2a) ==="
python -I -B "$PkgDir\py_oracle\verify_f0_parity.py" --bin "$r1\fg1_f0.bin" --out-json "$AttDir\FG1-F0-PARITY.json"
if ($LASTEXITCODE -ne 0) { throw "VERIFY_F0_PARITY FAILED ($LASTEXITCODE)" }

Write-Host "=== [6/7] Independent verify_fg1.py (FG1-G2b) ==="
python -I -B "$PkgDir\py_oracle\verify_fg1.py" --bin-dir $r1 --fixture $FxBin --key $FxKey --seed-dir $SeedDir --out-json "$AttDir\FG1-VERIFY-REPORT.json"
if ($LASTEXITCODE -ne 0) { throw "VERIFY_FG1 FAILED ($LASTEXITCODE)" }

Write-Host "=== [7/7] Cold-H 0x00020500 (H=0,1,32 + seed-pack + byte-flip exit=4) (FG1-G4) ==="
foreach ($hz in @(0, 1, 32)) {
    $cd = "$Target\cold_h$hz"
    & $Exe --cold-write $cd $hz
    if ($LASTEXITCODE -ne 0) { throw "COLD WRITE H=$hz FAILED" }
    & $Exe --cold-verify $cd $hz
    if ($LASTEXITCODE -ne 0) { throw "COLD VERIFY H=$hz FAILED" }
    & $Exe --cold-tamper $cd
    if ($LASTEXITCODE -ne 0) { throw "COLD TAMPER H=$hz NOT CAUGHT" }
}
& $Exe --cold-verify $SeedDir 0
if ($LASTEXITCODE -ne 0) { throw "SEED PACK COLD VERIFY FAILED" }

$cf = "$Target\cold_seed_flip"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $cf
Copy-Item -Recurse $SeedDir $cf
$cb = [System.IO.File]::ReadAllBytes("$cf\gen_0000.cold_H.bin")
$cb[[int]($cb.Length / 2)] = $cb[[int]($cb.Length / 2)] -bxor 0xFF
[System.IO.File]::WriteAllBytes("$cf\gen_0000.cold_H.bin", $cb)
& $Exe --cold-verify $cf 0
if ($LASTEXITCODE -ne 4) { throw "COLD BYTE-FLIP EXPECTED exit=4, GOT $LASTEXITCODE" }
Write-Host "COLD_SEED_BYTE_FLIP_REFUSED exit=4 OK"

foreach ($cn in @("F0-MIRROR.json","F1-TERRARIUM.json","F2-SEAMS.json","F3-COPYWHEEL.json","F4-FACULTY.json","FG1-TIMING-SIDECAR.json")) {
    Copy-Item -Force "$r1\$cn" "$AttDir\$cn"
}
Write-Host "BUILD_AND_RUN_FG1_COMPLETE"
