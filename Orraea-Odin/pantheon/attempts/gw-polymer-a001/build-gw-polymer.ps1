param(
    [string]$OutDir = "C:\orraea-odin-target\pantheon\runs\gw-polymer-a001"
)
$ErrorActionPreference = "Stop"

$AttemptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$SrcDir = Join-Path $AttemptDir "src"
$TestDir = Join-Path $AttemptDir "tests"
$CliDir = Join-Path $AttemptDir "cli"
$OraclePath = Join-Path $AttemptDir "oracles\verify_gw_polymer.py"
$DonorDir = "C:\code land\clean-rust\Orraea-Odin\glasswing-tempest-a002\src"

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# 1. Hygiene scan strictly on gw-polymer-a001/src/*.odin
$srcFiles = Get-ChildItem -Path $SrcDir -Filter "*.odin"
$floatHits = 0; $doHits = 0; $divModHits = 0
foreach ($f in $srcFiles) {
    $lines = Get-Content -Path $f.FullName
    foreach ($ln in $lines) {
        $code = ($ln -split "//")[0]
        if ($code -match '\b(f16|f32|f64|float)\b') { $floatHits++; Write-Host "FLOAT_HIT $($f.Name): $ln" }
        if ($code -match '\bdo\b') { $doHits++; Write-Host "DO_HIT $($f.Name): $ln" }
        $nostr = $code -replace '"[^"]*"', '""'
        if ($nostr -match '(?<![:/\w])[/](?![/*=])' -or $nostr -match '%') { $divModHits++; Write-Host "DIVMOD_HIT $($f.Name): $ln" }
    }
}
Write-Host "HYGIENE float=$floatHits do=$doHits src_divmod=$divModHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divModHits -ne 0) {
    throw "Hygiene check failed"
}

# 2. Odin tests (zero-alloc tracking allocator, ABI sizes, coverage, conflict gate, chain)
$KitsuneCol = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
$TestExe = Join-Path $OutDir "gw_poly_test.exe"
& odin test $TestDir "-collection:kitsune=$KitsuneCol" -out:$TestExe -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-packages:pantheon_gw_polymer,pantheon_gw_polymer_tests -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test failed" }

# 3. Build CLI
$CliExe = Join-Path $OutDir "gw_polymer_a001_cli.exe"
& odin build $CliDir "-collection:kitsune=$KitsuneCol" -out:$CliExe -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-packages:pantheon_gw_polymer,main -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

# 4. Run 1 & Run 2 determinism check
$R1Dir = Join-Path $OutDir "run1"
$R2Dir = Join-Path $OutDir "run2"
New-Item -ItemType Directory -Force -Path $R1Dir | Out-Null
New-Item -ItemType Directory -Force -Path $R2Dir | Out-Null

& $CliExe --out-dir $R1Dir
if ($LASTEXITCODE -ne 0) { throw "run1 failed" }
& $CliExe --out-dir $R2Dir
if ($LASTEXITCODE -ne 0) { throw "run2 failed" }

$h1 = (Get-FileHash (Join-Path $R1Dir "gwp_receipts.bin") -Algorithm SHA256).Hash
$h2 = (Get-FileHash (Join-Path $R2Dir "gwp_receipts.bin") -Algorithm SHA256).Hash
$s1 = (Get-FileHash (Join-Path $R1Dir "GWP-SUMMARY.json") -Algorithm SHA256).Hash
$s2 = (Get-FileHash (Join-Path $R2Dir "GWP-SUMMARY.json") -Algorithm SHA256).Hash
Write-Host "DET_BIN h1=$h1 h2=$h2 eq=$($h1 -eq $h2)"
Write-Host "DET_SUM s1=$s1 s2=$s2 eq=$($s1 -eq $s2)"
if ($h1 -ne $h2) { throw "Determinism check failed on gwp_receipts.bin" }

Copy-Item -Force (Join-Path $R1Dir "gwp_receipts.bin") (Join-Path $OutDir "gwp_receipts.bin")
Copy-Item -Force (Join-Path $R1Dir "GWP-SUMMARY.json") (Join-Path $OutDir "GWP-SUMMARY.json")

# 5. Native snapshot verify + 1-byte flip (expect exit 4)
& $CliExe --verify-snapshot (Join-Path $OutDir "gwp_receipts.bin")
if ($LASTEXITCODE -ne 0) { throw "clean snapshot verify failed" }
$FlipPath = Join-Path $OutDir "gwp_receipts_flipped.bin"
$bytes = [System.IO.File]::ReadAllBytes((Join-Path $OutDir "gwp_receipts.bin"))
$bytes[123] = $bytes[123] -bxor 0x01
[System.IO.File]::WriteAllBytes($FlipPath, $bytes)
& $CliExe --verify-snapshot $FlipPath
$flipExit = $LASTEXITCODE
Remove-Item -Force $FlipPath
Write-Host "BYTE_FLIP_EXIT=$flipExit"
if ($flipExit -ne 4) { throw "Expected exit 4 on flipped snapshot, got $flipExit" }

# 6. Clean-room Python oracle
& python -I -B $OraclePath $OutDir
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }

# 7. Donor post-check
$preSnap = Get-Content (Join-Path $OutDir "pre_donor_snapshot.json") -Raw | ConvertFrom-Json
$changed = 0
$total = 0
foreach ($prop in $preSnap.files.PSObject.Properties) {
    $total++
    $p = $prop.Name
    $expected = $prop.Value.sha256.ToLower()
    $cur = (Get-FileHash $p -Algorithm SHA256).Hash.ToLower()
    if ($cur -ne $expected) {
        $changed++
        Write-Host "DONOR_CHANGED $p"
    }
}
Write-Host "POST_DONOR changed=$changed/$total"
if ($changed -ne 0) { throw "Donor files changed!" }

Write-Host "BUILD_AND_VERIFY_OK"
