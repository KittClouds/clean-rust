$ErrorActionPreference = "Stop"

$RepoRoot = "C:\code land\clean-rust"
$Orraea   = "$RepoRoot\Orraea-Odin"
$PkgDir   = "$Orraea\camp-fang-a002"
$Target   = "C:\orraea-odin-target\camp-fang-a002"
$Exe      = "$Target\camp_fang_a002.exe"
$Odin     = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Kitsune  = "$Orraea\kitsune-fst\src"
$AttDir   = "$PkgDir\attempts\a002"
$FxBin    = "$Target\fixture\fg2_foreign_traces_q16.bin"
$FxKey    = "$Target\fixture\fg2_foreign_traces_key.json"
$BpDir    = "$Target\tenaea-r1-blueprint-pack"

New-Item -ItemType Directory -Force -Path $Target | Out-Null
New-Item -ItemType Directory -Force -Path $AttDir | Out-Null

Write-Host "=== [1/6] Hygiene Audit (FG2-G0) ==="
$srcFiles = @(Get-ChildItem -Path "$PkgDir\src","$PkgDir\cli_a002" -Filter "*.odin" -File)
$floatHits = 0; $doHits = 0; $sibHits = 0; $ocHits = 0; $gfDivHits = 0
foreach ($f in $srcFiles) {
    $txt = Get-Content -Path $f.FullName -Raw
    $floatHits += ([regex]::Matches($txt, '\b(f16|f32|f64|float|complex32|complex64|complex128)\b')).Count
    $doHits    += ([regex]::Matches($txt, '\bdo\b')).Count
    $sibHits   += ([regex]::Matches($txt, '(victy/tile_w[012]_|sk_0[0-9]_)')).Count
    $ocHits    += ([regex]::Matches($txt, 'Ocellus_Receipt')).Count
    if ($f.Name -eq "fg2_g3_gf257.odin") {
        # Check GF(257) hot procs (lines 1..100) have ZERO % or /!
        $lines = Get-Content -Path $f.FullName | Select-Object -First 100
        $gfCode = ($lines | Where-Object { $_ -notmatch '^\s*(//|import )' }) -join "`n"
        $gfDivHits += ([regex]::Matches($gfCode, '(?<!/)%(?!%)|(?<!/)/(?![/*])')).Count
    }
}
Write-Host "HYGIENE float=$floatHits do=$doHits gf257_divmod=$gfDivHits sibling_tile_imports=$sibHits ocellus=$ocHits"
if ($floatHits -gt 0 -or $doHits -gt 0 -or $gfDivHits -gt 0 -or $sibHits -gt 0 -or $ocHits -gt 0) { throw "HYGIENE FAIL" }

Write-Host "=== [2/6] Compile camp_fang_a002.exe (-o:speed -microarch:native -vet) ==="
& $Odin build "$PkgDir\cli_a002" "-collection:kitsune=$Kitsune" "-out:$Exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "ODIN BUILD FAILED ($LASTEXITCODE)" }

Write-Host "=== [3/6] 1T == 16T Spot Check (FG2-G1a) ==="
& $Exe --spot-1t-16t --fixture $FxBin
if ($LASTEXITCODE -ne 0) { throw "SPOT 1T==16T FAILED ($LASTEXITCODE)" }

Write-Host "=== [4/6] Dual-Pass 16T Full Sweep (221,184 eps x 2 = RUN-01 vs RUN-02) ==="
$r1 = "$Target\run01"
$r2 = "$Target\run02"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $r1, $r2, $BpDir
& $Exe --all --threads 16 --fixture $FxBin --out $r1 --summaries --bp-dir $BpDir
if ($LASTEXITCODE -ne 0) { throw "RUN-01 FAILED ($LASTEXITCODE)" }
& $Exe --all --threads 16 --fixture $FxBin --out $r2 --summaries
if ($LASTEXITCODE -ne 0) { throw "RUN-02 FAILED ($LASTEXITCODE)" }

$detFiles = @("fg2_g1.bin","fg2_g2.bin","fg2_g3.bin","fg2_g4.bin","fg2_g5.bin","G1-CURL.json","G2-SWITCH.json","G3-GF257.json","G4-NONCOMM.json","G5-ACTIVE.json")
foreach ($fn in $detFiles) {
    $h1 = (Get-FileHash "$r1\$fn" -Algorithm SHA256).Hash.ToLower()
    $h2 = (Get-FileHash "$r2\$fn" -Algorithm SHA256).Hash.ToLower()
    if ($h1 -ne $h2) { throw "DET_MISMATCH $fn $h1 != $h2" }
    Write-Host "DET_OK $fn $h1"
}

Write-Host "=== [5/6] Independent verify_fg2.py (FG2-G2) ==="
python -I -B "$PkgDir\py_oracle\verify_fg2.py" --bin-dir $r1 --fixture $FxBin --key $FxKey --bp-dir $BpDir --out-json "$AttDir\FG2-VERIFY-REPORT.json"
if ($LASTEXITCODE -ne 0) { throw "VERIFY_FG2 FAILED ($LASTEXITCODE)" }

Write-Host "=== [6/6] Cold-H 0x00020500 (H=0,1,32 + blueprint pack + byte-flip exit=4) (FG2-G4) ==="
foreach ($hz in @(0, 1, 32)) {
    $cd = "$Target\cold_h$hz"
    & $Exe --cold-write $cd $hz
    if ($LASTEXITCODE -ne 0) { throw "COLD WRITE H=$hz FAILED" }
    & $Exe --cold-verify $cd $hz
    if ($LASTEXITCODE -ne 0) { throw "COLD VERIFY H=$hz FAILED" }
    & $Exe --cold-tamper $cd
    if ($LASTEXITCODE -ne 0) { throw "COLD TAMPER H=$hz NOT CAUGHT" }
}
& $Exe --cold-verify $BpDir 0
if ($LASTEXITCODE -ne 0) { throw "BLUEPRINT PACK COLD VERIFY FAILED" }

$cf = "$Target\cold_bp_flip"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $cf
Copy-Item -Recurse $BpDir $cf
$cb = [System.IO.File]::ReadAllBytes("$cf\gen_0000.cold_H.bin")
$cb[[int]($cb.Length / 2)] = $cb[[int]($cb.Length / 2)] -bxor 0xFF
[System.IO.File]::WriteAllBytes("$cf\gen_0000.cold_H.bin", $cb)
& $Exe --cold-verify $cf 0
if ($LASTEXITCODE -ne 4) { throw "COLD BYTE-FLIP EXPECTED exit=4, GOT $LASTEXITCODE" }
Write-Host "COLD_BP_BYTE_FLIP_REFUSED exit=4 OK"

foreach ($cn in @("G1-CURL.json","G2-SWITCH.json","G3-GF257.json","G4-NONCOMM.json","G5-ACTIVE.json","FG2-TIMING-SIDECAR.json")) {
    Copy-Item -Force "$r1\$cn" "$AttDir\$cn"
}
Write-Host "BUILD_AND_RUN_FG2_COMPLETE"
