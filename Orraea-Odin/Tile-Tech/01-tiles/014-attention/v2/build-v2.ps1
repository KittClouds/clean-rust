param(
    [string]$TargetRoot = 'C:\orraea-odin-target\attention\v2'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$V2Root    = $PSScriptRoot
$AttnRoot  = Split-Path -Parent $V2Root
$Orraea    = Split-Path -Parent $AttnRoot
$OdinExe   = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$cbwaSrc   = Join-Path $Orraea 'cbwa-v2\src'
$mnSrc     = Join-Path $Orraea 'mnemosyne-bc01\src'
$kitSrc    = Join-Path $Orraea 'kitsune-fst\src'
$abiSrc    = Join-Path $Orraea 'orraea-eyes\ocellus_abi_v2'
$Attempts  = Join-Path $AttnRoot 'attempts\v2'

New-Item -ItemType Directory -Force -Path $TargetRoot, $Attempts | Out-Null

# 1. Hygiene scan
$floatHits = 0; $doHits = 0; $brightHits = 0
Get-ChildItem -LiteralPath $V2Root -Filter '*.odin' | ForEach-Object {
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { Write-Output "FLOAT_HIT:$($_.Name):$($i+1): $raw"; $floatHits++ }
        if ($noStr -match '\bdo\b') { Write-Output "DO_HIT:$($_.Name):$($i+1): $raw"; $doHits++ }
        if ($noStr -match '\b(bright_eye|alpha_eye|physical_eye|dynamic_eye)\b') { Write-Output "BRIGHT_HIT:$($_.Name):$($i+1): $raw"; $brightHits++ }
    }
}
Write-Output "ATTN_V2_HYGIENE float_hits=$floatHits do_hits=$doHits bright_eye_hits=$brightHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $brightHits -ne 0) { throw "V2 Hygiene failed!" }

# 2. Custody snapshot (incl. attention\src a001 frozen!)
function Snap([string]$d) {
    (Get-ChildItem -LiteralPath $d -File | Sort-Object Name | ForEach-Object {
        "$($_.Name)=$((Get-FileHash -Algorithm SHA256 -LiteralPath $_.FullName).Hash.ToLower())"
    }) -join "`n"
}
$watchDirs = @(
    $abiSrc,
    (Join-Path $AttnRoot 'src'),
    (Join-Path $AttnRoot 'cli_a001'),
    (Join-Path $AttnRoot 'python_crucible_r2'),
    (Join-Path $Orraea 'act\src'),
    (Join-Path $Orraea 'synapse\src')
)
$preSnap = ($watchDirs | ForEach-Object { Snap $_ }) -join "`n---`n"

# 3. Build V2
$exe  = Join-Path $TargetRoot 'attention_v2.exe'
$bOut = Join-Path $TargetRoot 'build.stdout.txt'
$bErr = Join-Path $TargetRoot 'build.stderr.txt'
$bFlags = @(
    'build', "`"$V2Root`"", "-out:`"$exe`"",
    "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors',
    '-vet-packages:main'
)
$pb = Start-Process -FilePath $OdinExe -ArgumentList $bFlags -WorkingDirectory $V2Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput $bOut -RedirectStandardError $bErr
if ($pb.ExitCode -ne 0) { throw "V2 Build failed ($($pb.ExitCode)):`n$(Get-Content -Raw $bOut)`n$(Get-Content -Raw $bErr)" }
Write-Output "V2_BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

# 4. Dual-pass RUN-01 == RUN-02 determinism
$r1 = Join-Path $TargetRoot 'run1'; $r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1, $r2 | Out-Null
& $exe $r1
if ($LASTEXITCODE -ne 0) { throw "V2 RUN-01 failed" }
& $exe $r2
if ($LASTEXITCODE -ne 0) { throw "V2 RUN-02 failed" }
foreach ($fn in @('ATTN-V2-RECEIPT.json', 'ATTN-V2-LUT16-64B-Q20.bin', 'ATTN-V2-LUT16-64B-Q24.bin')) {
    $h1 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r1 $fn)).Hash.ToLower()
    $h2 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r2 $fn)).Hash.ToLower()
    if ($h1 -ne $h2) { throw "V2 DETERMINISM MISMATCH on ${fn}: $h1 vs $h2" }
    Copy-Item -Force -LiteralPath (Join-Path $r1 $fn) -Destination (Join-Path $TargetRoot $fn)
    if ($fn -notlike '*.bin') { Copy-Item -Force -LiteralPath (Join-Path $r1 $fn) -Destination (Join-Path $Attempts $fn) }
    Write-Output "V2_DET_OK $fn sha256=$h1"
}
Copy-Item -Force -LiteralPath (Join-Path $r1 'ATTN-V2-BENCH.csv') -Destination (Join-Path $TargetRoot 'ATTN-V2-BENCH.csv')
Copy-Item -Force -LiteralPath (Join-Path $r1 'ATTN-V2-BENCH.csv') -Destination (Join-Path $Attempts 'ATTN-V2-BENCH.csv')

$postSnap = ($watchDirs | ForEach-Object { Snap $_ }) -join "`n---`n"
if ($preSnap -ne $postSnap) { throw "V2 CUSTODY VIOLATION!" }
Write-Output 'V2_CUSTODY=VERIFIED_UNCHANGED'

# 5. Clean-room Python V2 verifier
$vOut = & $PythonExe @('-B', (Join-Path $V2Root 'verify_v2.py'), $TargetRoot)
$vCode = $LASTEXITCODE
$vText = ($vOut -join "`n") + "`n"
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'ATTN-V2-ORACLE-VERIFY.json'), $vText, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText((Join-Path $Attempts 'ATTN-V2-ORACLE-VERIFY.json'), $vText, [System.Text.UTF8Encoding]::new($false))
Write-Output $vText
if ($vCode -ne 0) { throw "V2 Oracle verifier failed ($vCode)!" }
