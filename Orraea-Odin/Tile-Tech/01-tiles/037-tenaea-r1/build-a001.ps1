$ErrorActionPreference = "Stop"

$srcDir = "C:\code land\clean-rust\Orraea-Odin\tenaea-r1\src"
$cliDir = "C:\code land\clean-rust\Orraea-Odin\tenaea-r1\cli_a001"
$tgt    = "C:\orraea-odin-target\tenaea-r1"
$exe    = Join-Path $tgt "tenaea_r1_a001.exe"

New-Item -ItemType Directory -Force -Path $tgt | Out-Null

Write-Output "=== 1. HYGIENE WATCHDOG ==="
$odinFiles = Get-ChildItem $srcDir -Filter "*.odin"
$floatHits = 0; $doHits = 0; $brightHits = 0; $divHits = 0
foreach ($f in $odinFiles) {
    $lines = Get-Content $f.FullName
    foreach ($ln in $lines) {
        $code = ($ln -split "//")[0]
        if ($code -match "\b(f16|f32|f64|f16le|f32le|f64le)\b") { $floatHits++ }
        if ($code -match "\bdo\b") { $doHits++ }
        if ($code -match "bright_eye|ocellus_abi_v2") { $brightHits++ }
        $codeNoStr = $code -replace '"[^"]*"', '""'
        if ($f.Name -match "blocks_" -and $codeNoStr -match "(?<![/\*])/(?![/\*=])|%(?!\s*[\)])") {
            Write-Output "DIVMOD_HIT $($f.Name): $ln"
            $divHits++
        }
    }
}
Write-Output "TN1_HYGIENE float_hits=$floatHits do_hits=$doHits bright_eye_hits=$brightHits core_divmod=$divHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $brightHits -ne 0 -or $divHits -ne 0) {
    throw "HYGIENE FAILED!"
}

$kitsuneCol = "-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"

Write-Output "=== 2. ODIN TEST ==="
odin test $srcDir $kitsuneCol -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:(Join-Path $tgt "tn1_test.exe")
if ($LASTEXITCODE -ne 0) { throw "odin test failed ($LASTEXITCODE)" }

Write-Output "=== 3. ODIN BUILD (bounds checks ON) ==="
odin build $cliDir $kitsuneCol -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:$exe
if ($LASTEXITCODE -ne 0) { throw "odin build failed ($LASTEXITCODE)" }
Write-Output ("EXE size=" + (Get-Item $exe).Length + " sha256=" + (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower())

Write-Output "=== 4. 1T == 16T SPOT CHECK ==="
& $exe --spot-1t-16t
if ($LASTEXITCODE -ne 0) { throw "spot 1T==16T failed ($LASTEXITCODE)" }

Write-Output "=== 5. DUAL-PASS FULL MATRIX (RUN-01 vs RUN-02) ==="
$r1 = Join-Path $tgt "run01"
$r2 = Join-Path $tgt "run02"
$frozen = Join-Path $tgt "tenaea-r1-frozen-capsule"
& $exe --all --threads 16 --out $r1 --summaries --cold-export $frozen --cold-h 0
if ($LASTEXITCODE -ne 0) { throw "run01 failed ($LASTEXITCODE)" }
& $exe --all --threads 16 --out $r2 --summaries
if ($LASTEXITCODE -ne 0) { throw "run02 failed ($LASTEXITCODE)" }

$allMatch = $true
0..7 | ForEach-Object {
    $f1 = Join-Path $r1 "tn1_r$_.bin"
    $f2 = Join-Path $r2 "tn1_r$_.bin"
    $h1 = (Get-FileHash -Algorithm SHA256 $f1).Hash.ToLower()
    $h2 = (Get-FileHash -Algorithm SHA256 $f2).Hash.ToLower()
    $sz = (Get-Item $f1).Length
    $ok = ($h1 -eq $h2)
    if (-not $ok) { $allMatch = $false }
    Write-Output "RUN_PARITY r$_ bytes=$sz match=$ok sha=$h1"
}
if (-not $allMatch) { throw "RUN-01 vs RUN-02 MISMATCH!" }
$s1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 "TN1-SUMMARY.json")).Hash.ToLower()
$s2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 "TN1-SUMMARY.json")).Hash.ToLower()
Write-Output "SUMMARY_MATCH=$($s1 -eq $s2) sha=$s1"
if ($s1 -ne $s2) { throw "TN1-SUMMARY.json mismatch!" }

Write-Output "=== 6. COLD-H H=0/1/32, 3/3 TAMPER & BYTE-FLIP EXIT=4 ==="
& $exe --cold-verify $frozen
if ($LASTEXITCODE -ne 0) { throw "cold-verify H=0 failed" }
& $exe --cold-export (Join-Path $tgt "cold_h1") --cold-h 1
& $exe --cold-verify (Join-Path $tgt "cold_h1")
if ($LASTEXITCODE -ne 0) { throw "cold-verify H=1 failed" }
& $exe --cold-export (Join-Path $tgt "cold_h32") --cold-h 32
& $exe --cold-verify (Join-Path $tgt "cold_h32")
if ($LASTEXITCODE -ne 0) { throw "cold-verify H=32 failed" }

& $exe --cold-tamper $frozen
if ($LASTEXITCODE -ne 0) { throw "cold-tamper 3/3 failed" }

# Permanent byte-flip copy -> MUST exit 4!
$flipDir = Join-Path $tgt "cold_flip_test"
Remove-Item -Recurse -Force $flipDir -ErrorAction SilentlyContinue
Copy-Item -Recurse $frozen $flipDir
$binPath = Join-Path $flipDir "gen_0000.cold_H.bin"
$bytes = [System.IO.File]::ReadAllBytes($binPath)
$bytes[200] = $bytes[200] -bxor 0xFF
[System.IO.File]::WriteAllBytes($binPath, $bytes)
& $exe --cold-verify $flipDir
$flipCode = $LASTEXITCODE
Write-Output "COLD_BYTE_FLIP_EXIT=$flipCode"
if ($flipCode -ne 4) { throw "Expected exit=4 on byte flip, got $flipCode" }
Write-Output "ALL_BUILD_AND_RUNTIME_GATES_PASSED"
