param(
    [string]$TargetRoot = 'C:\orraea-odin-target\attention\a001'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$AttnRoot  = $PSScriptRoot
$Orraea    = Split-Path -Parent $AttnRoot
$OdinExe   = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$cbwaSrc   = Join-Path $Orraea 'cbwa-v2\src'
$mnSrc     = Join-Path $Orraea 'mnemosyne-bc01\src'
$kitSrc    = Join-Path $Orraea 'kitsune-fst\src'
$abiSrc    = Join-Path $Orraea 'orraea-eyes\ocellus_abi_v2'
$Attempts  = Join-Path $AttnRoot 'attempts\a001'

New-Item -ItemType Directory -Force -Path $TargetRoot, $Attempts | Out-Null

# 1. Static hygiene scan: zero floats, zero `do`, zero bright-eye
$floatHits = 0; $doHits = 0; $brightHits = 0
foreach ($sub in @('src', 'cli_a001')) {
    Get-ChildItem -LiteralPath (Join-Path $AttnRoot $sub) -Filter '*.odin' | ForEach-Object {
        $lines = Get-Content -LiteralPath $_.FullName
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $raw = ($lines[$i] -replace '//.*$', '')
            $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
            if ($noStr -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { Write-Output "FLOAT_HIT:$($_.Name):$($i+1): $raw"; $floatHits++ }
            if ($noStr -match '\bdo\b') { Write-Output "DO_HIT:$($_.Name):$($i+1): $raw"; $doHits++ }
            if ($noStr -match '\b(bright_eye|alpha_eye|physical_eye|dynamic_eye)\b') { Write-Output "BRIGHT_HIT:$($_.Name):$($i+1): $raw"; $brightHits++ }
        }
    }
}
Write-Output "ATTN_HYGIENE float_hits=$floatHits do_hits=$doHits bright_eye_hits=$brightHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $brightHits -ne 0) { throw "Hygiene failed!" }

# 2. Predecessor custody snapshot (ALL 14 frozen dirs incl. synapse, act, python_crucible_r2!)
function Snap([string]$d) {
    (Get-ChildItem -LiteralPath $d -File | Sort-Object Name | ForEach-Object {
        "$($_.Name)=$((Get-FileHash -Algorithm SHA256 -LiteralPath $_.FullName).Hash.ToLower())"
    }) -join "`n"
}
$watchDirs = @(
    $abiSrc,
    (Join-Path $Orraea 'act\src'),
    (Join-Path $Orraea 'act\v2'),
    (Join-Path $Orraea 'synapse\src'),
    (Join-Path $Orraea 'synapse\v2'),
    (Join-Path $Orraea 'vitalis\src'),
    (Join-Path $Orraea 'aether_mnemosyne\src'),
    (Join-Path $Orraea 'dendrite_axon\src'),
    (Join-Path $Orraea 'spectre\src'),
    (Join-Path $Orraea 'phantomwing\src'),
    (Join-Path $Orraea 'prism\src'),
    (Join-Path $Orraea 'reality-sigma\src'),
    (Join-Path $Orraea 'chronospindle\src'),
    $cbwaSrc,
    $mnSrc,
    (Join-Path $AttnRoot 'python_crucible_r2')
)
$preSnap = ($watchDirs | ForEach-Object { Snap $_ }) -join "`n---`n"

# 3. Odin tests
$tExe = Join-Path $TargetRoot 'attn_test.exe'
$tOut = Join-Path $TargetRoot 'test.stdout.txt'
$tErr = Join-Path $TargetRoot 'test.stderr.txt'
$tFlags = @(
    'test', "`"$(Join-Path $AttnRoot 'src')`"", "-out:`"$tExe`"", '-keep-executable',
    "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors',
    '-vet-packages:attention'
)
$pt = Start-Process -FilePath $OdinExe -ArgumentList $tFlags -WorkingDirectory $AttnRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $tOut -RedirectStandardError $tErr
if ($pt.ExitCode -ne 0) { throw "odin test failed ($($pt.ExitCode)):`n$(Get-Content -Raw $tOut)`n$(Get-Content -Raw $tErr)" }
Write-Output (Get-Content -Raw $tErr)

# 4. Build CLI executable
$exe  = Join-Path $TargetRoot 'attention_a001.exe'
$bOut = Join-Path $TargetRoot 'build.stdout.txt'
$bErr = Join-Path $TargetRoot 'build.stderr.txt'
$bFlags = @(
    'build', "`"$(Join-Path $AttnRoot 'cli_a001')`"", "-out:`"$exe`"",
    "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors',
    '-vet-packages:main'
)
$pb = Start-Process -FilePath $OdinExe -ArgumentList $bFlags -WorkingDirectory $AttnRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $bOut -RedirectStandardError $bErr
if ($pb.ExitCode -ne 0) { throw "Build failed ($($pb.ExitCode)):`n$(Get-Content -Raw $bOut)`n$(Get-Content -Raw $bErr)" }
Write-Output "BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

# 5. Dual-pass RUN-01 == RUN-02 determinism check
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

$detFiles = @('ATTN-A001-RECEIPT.json', 'ATTN-A001-EXP-PTS.bin', 'ATTN-A001-EXP-IVS.bin', 'ATTN-A001-BCA.csv', 'ATTN-A001-GDA2.csv')
foreach ($fn in $detFiles) {
    $h1 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r1 $fn)).Hash.ToLower()
    $h2 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r2 $fn)).Hash.ToLower()
    if ($h1 -ne $h2) { throw "DETERMINISM MISMATCH on ${fn}: $h1 vs $h2" }
    Copy-Item -Force -LiteralPath (Join-Path $r1 $fn) -Destination (Join-Path $TargetRoot $fn)
    if ($fn -notlike '*.bin') { Copy-Item -Force -LiteralPath (Join-Path $r1 $fn) -Destination (Join-Path $Attempts $fn) }
    Write-Output "DET_OK $fn sha256=$h1"
}
# Copy ODA & BENCH (note: ODA includes wall_ns so compare structure, copy run1)
foreach ($fn in @('ATTN-A001-ODA.csv', 'ATTN-A001-BENCH.csv')) {
    Copy-Item -Force -LiteralPath (Join-Path $r1 $fn) -Destination (Join-Path $TargetRoot $fn)
    Copy-Item -Force -LiteralPath (Join-Path $r1 $fn) -Destination (Join-Path $Attempts $fn)
}
Write-Output "RUN1_WALL_MS=$run1Ms"

# 6. Child-process Cold-H H0 / H1 / H32 + tamper + byte-flip refusal
foreach ($hz in @(0, 1, 32)) {
    $cdir = Join-Path $TargetRoot "cold_h_$hz"
    $w = & $exe --cold-write $cdir $hz
    if ($LASTEXITCODE -ne 0) { throw "Cold-H write failed H$hz" }
    $v = & $exe --cold-verify $cdir $hz
    if ($LASTEXITCODE -ne 0) { throw "Cold-H verify failed H$hz" }
    $tm = & $exe --cold-tamper $cdir $hz
    if ($LASTEXITCODE -ne 0) { throw "Cold-H tamper check failed H$hz" }
    Write-Output $w; Write-Output $v; Write-Output $tm
}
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

# 7. Post-run predecessor custody check
$postSnap = ($watchDirs | ForEach-Object { Snap $_ }) -join "`n---`n"
if ($preSnap -ne $postSnap) { throw "PREDECESSOR CUSTODY VIOLATION!" }
Write-Output 'PREDECESSOR_CUSTODY=VERIFIED_UNCHANGED (16 dirs)'

# 8. Clean-room Python verifier
if (Test-Path -LiteralPath (Join-Path $AttnRoot 'oracles\verify_attn.py')) {
    $vOut = & $PythonExe @('-B', (Join-Path $AttnRoot 'oracles\verify_attn.py'), $TargetRoot)
    $vCode = $LASTEXITCODE
    $vText = ($vOut -join "`n") + "`n"
    [System.IO.File]::WriteAllText((Join-Path $TargetRoot 'ATTN-A001-ORACLE-VERIFY.json'), $vText, [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText((Join-Path $Attempts 'ATTN-A001-ORACLE-VERIFY.json'), $vText, [System.Text.UTF8Encoding]::new($false))
    Write-Output $vText
    if ($vCode -ne 0) { throw "Oracle verifier failed ($vCode)!" }
}
