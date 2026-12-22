param(
    [string]$TargetRoot = 'C:\orraea-odin-target\phantomwing\a001'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PwRoot    = $PSScriptRoot
$Orraea    = Split-Path -Parent $PwRoot
$OdinExe   = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$gwSrc     = Join-Path $Orraea 'glasswing-tempest-a002\src'
$csSrc     = Join-Path $Orraea 'chronospindle\src'
$prSrc     = Join-Path $Orraea 'prism\src'
$cbwaSrc   = Join-Path $Orraea 'cbwa-v2\src'
$mnSrc     = Join-Path $Orraea 'mnemosyne-bc01\src'
$abiSrc    = Join-Path $Orraea 'orraea-eyes\ocellus_abi_v2'
$kitSrc    = Join-Path $Orraea 'kitsune-fst\src'

New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# 1. Static hygiene scan: zero float, zero do, zero bright-eye in src/ and cli_a001/ (do=0)
$floatHits = 0; $doHits = 0; $brightHits = 0
Get-ChildItem -LiteralPath (Join-Path $PwRoot 'src') -Filter '*.odin' | ForEach-Object {
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { Write-Output "FLOAT_HIT:$($_.Name):$($i+1): $raw"; $floatHits++ }
        if ($noStr -match '\bdo\b') { Write-Output "DO_HIT:$($_.Name):$($i+1): $raw"; $doHits++ }
        if ($noStr -match '\b(bright_eye|alpha_eye|physical_eye|dynamic_eye)\b') { Write-Output "BRIGHT_HIT:$($_.Name):$($i+1): $raw"; $brightHits++ }
    }
}
Get-ChildItem -LiteralPath (Join-Path $PwRoot 'cli_a001') -Filter '*.odin' | ForEach-Object {
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\b(f16|f32|f64|float)\b') { Write-Output "FLOAT_HIT_CLI:$($_.Name):$($i+1): $raw"; $floatHits++ }
        if ($noStr -match '\bdo\b') { Write-Output "DO_HIT_CLI:$($_.Name):$($i+1): $raw"; $doHits++ }
    }
}
Write-Output "PW_HYGIENE float_hits=$floatHits do_hits=$doHits bright_eye_hits=$brightHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $brightHits -ne 0) { throw "Hygiene failed!" }

# 2. Pre-run custody hash snapshot of frozen predecessors
function Snapshot-Dir([string]$d) {
    (Get-ChildItem -LiteralPath $d -Filter '*.odin' -File | Sort-Object Name | ForEach-Object {
        "$($_.Name)=$((Get-FileHash -Algorithm SHA256 -LiteralPath $_.FullName).Hash.ToLower())"
    }) -join "`n"
}
$preHash = (Snapshot-Dir $gwSrc) + "`n" + (Snapshot-Dir $csSrc) + "`n" + (Snapshot-Dir $prSrc) + "`n" + (Snapshot-Dir $abiSrc)

# 3. Odin tests (bounds checks ON, strict vet, -keep-executable)
$tOut = Join-Path $TargetRoot 'test.stdout.txt'
$tErr = Join-Path $TargetRoot 'test.stderr.txt'
$tExe = Join-Path $TargetRoot 'phantomwing_test.exe'
$tFlags = @(
    'test', "`"$(Join-Path $PwRoot 'src')`"", "-out:`"$tExe`"", '-keep-executable',
    "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors',
    '-vet-packages:phantomwing'
)
$pt = Start-Process -FilePath $OdinExe -ArgumentList $tFlags -WorkingDirectory $PwRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $tOut -RedirectStandardError $tErr
Write-Output (Get-Content -Raw $tOut)
if ($pt.ExitCode -ne 0) { throw "odin test failed ($($pt.ExitCode)): $(Get-Content -Raw $tErr)" }

# 4. Build CLI executable
$exe  = Join-Path $TargetRoot 'phantomwing_a001.exe'
$bOut = Join-Path $TargetRoot 'build.stdout.txt'
$bErr = Join-Path $TargetRoot 'build.stderr.txt'
$bFlags = @(
    'build', "`"$(Join-Path $PwRoot 'cli_a001')`"", "-out:`"$exe`"",
    "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors',
    '-vet-packages:main'
)
$pb = Start-Process -FilePath $OdinExe -ArgumentList $bFlags -WorkingDirectory $PwRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $bOut -RedirectStandardError $bErr
if ($pb.ExitCode -ne 0) { throw "Build failed ($($pb.ExitCode)):`n$(Get-Content -Raw $bOut)`n$(Get-Content -Raw $bErr)" }
Write-Output "BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

# 5. Dual-pass determinism RUN-01 vs RUN-02
$r1 = Join-Path $TargetRoot 'run1'
$r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1, $r2 | Out-Null
$sw = [System.Diagnostics.Stopwatch]::StartNew()
& $exe $r1
if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed" }
$sw.Stop()
$run1Ms = [math]::Round($sw.Elapsed.TotalMilliseconds, 2)
& $exe $r2
if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed" }

foreach ($fn in @('PW-A001-FUNCTIONAL-RECEIPT.json', 'PW-A001-COMPILER.csv', 'PW-A001-WORLDS.csv')) {
    $h1 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r1 $fn)).Hash.ToLower()
    $h2 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r2 $fn)).Hash.ToLower()
    if ($h1 -ne $h2) { throw "DETERMINISM MISMATCH on ${fn}: $h1 vs $h2" }
    Copy-Item -Force -LiteralPath (Join-Path $r1 $fn) -Destination (Join-Path $TargetRoot $fn)
    Write-Output "DET_OK $fn sha256=$h1"
}
Copy-Item -Force -LiteralPath (Join-Path $r1 'PW-A001-TIMING-SIDECAR.json') -Destination (Join-Path $TargetRoot 'PW-A001-TIMING-SIDECAR.json')
Write-Output "RUN1_WALL_MS=$run1Ms"

# 6. Child-process Cold-H H0 / H1 / H32 + tamper refusal
foreach ($hz in @(0, 1, 32)) {
    $cdir = Join-Path $TargetRoot "cold_h_$hz"
    & $exe --cold-write $cdir $hz
    if ($LASTEXITCODE -ne 0) { throw "Cold-H write failed H$hz" }
    & $exe --cold-verify $cdir $hz
    if ($LASTEXITCODE -ne 0) { throw "Cold-H verify failed H$hz" }
    & $exe --cold-tamper $cdir $hz
    if ($LASTEXITCODE -ne 0) { throw "Cold-H tamper check failed H$hz" }
}
# Byte-flip corruption test on H32 gen_0000.cold_H.bin
$corruptDir = Join-Path $TargetRoot 'cold_h_32_corrupt'
if (Test-Path -LiteralPath $corruptDir) { Remove-Item -Recurse -Force -LiteralPath $corruptDir }
Copy-Item -Recurse -Force -LiteralPath (Join-Path $TargetRoot 'cold_h_32') -Destination $corruptDir
$binPath = Join-Path $corruptDir 'gen_0000.cold_H.bin'
$bytes = [System.IO.File]::ReadAllBytes($binPath)
$bytes[$bytes.Length - 17] = $bytes[$bytes.Length - 17] -bxor 0x55
[System.IO.File]::WriteAllBytes($binPath, $bytes)
$pCor = Start-Process -FilePath $exe -ArgumentList @('--cold-verify', "`"$corruptDir`"", '32') -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'corrupt.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'corrupt.err.txt')
if ($pCor.ExitCode -eq 0) { throw "Corrupt Cold-H frame was NOT refused!" }
Write-Output "COLD_H_BYTEFLIP_CORRUPT_REFUSED exit=$($pCor.ExitCode)"

# 7. Post-run custody verification
$postHash = (Snapshot-Dir $gwSrc) + "`n" + (Snapshot-Dir $csSrc) + "`n" + (Snapshot-Dir $prSrc) + "`n" + (Snapshot-Dir $abiSrc)
if ($preHash -ne $postHash) { throw "PREDECESSOR CUSTODY VIOLATION!" }
Write-Output 'PREDECESSOR_CUSTODY=VERIFIED_UNCHANGED'

# 8. Clean-room Python oracle verification
$vOut = & $PythonExe @('-B', (Join-Path $PwRoot 'oracles\verify_pw.py'), $TargetRoot)
$vCode = $LASTEXITCODE
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'PW-A001-ORACLE-VERIFY.json'), ($vOut -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Output ($vOut -join "`n")
if ($vCode -ne 0) { throw "Oracle verifier reported failures (exit=$vCode)!" }
