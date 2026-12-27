param(
    [string]$TargetRoot = 'C:\orraea-odin-target\phantomwing-a003'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$Root      = $PSScriptRoot
$Orraea    = Split-Path -Parent $Root
$OdinExe   = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$pwRoot    = Join-Path $Orraea 'phantomwing'
$cbwaSrc   = Join-Path $Orraea 'cbwa-v2\src'
$mnSrc     = Join-Path $Orraea 'mnemosyne-bc01\src'
$kitSrc    = Join-Path $Orraea 'kitsune-fst\src'
$a002Rec   = 'C:\orraea-odin-target\phantomwing-a002\PW-A002-RECEIPT.json'

New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# 1. Static hygiene scan: zero float, zero do, zero / or % in src/
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
Get-ChildItem -LiteralPath (Join-Path $Root 'src') -Filter '*.odin' | ForEach-Object {
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { Write-Output "FLOAT_HIT:$($_.Name):$($i+1): $raw"; $floatHits++ }
        if ($noStr -match '\bdo\b') { Write-Output "DO_HIT:$($_.Name):$($i+1): $raw"; $doHits++ }
        if ($noStr -match '/') { Write-Output "DIV_HIT:$($_.Name):$($i+1): $raw"; $divHits++ }
        if ($noStr -match '%') { Write-Output "MOD_HIT:$($_.Name):$($i+1): $raw"; $modHits++ }
    }
}
Write-Output "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) { throw "Hygiene failed!" }

# 2. Odin unit tests (bounds checks ON, strict vet)
$tExe = Join-Path $TargetRoot 'pw_a003_test.exe'
$tOut = Join-Path $TargetRoot 'test.stdout.txt'
$tErr = Join-Path $TargetRoot 'test.stderr.txt'
$tFlags = @(
    'test', "`"$(Join-Path $Root 'src')`"", "-out:`"$tExe`"", '-keep-executable',
    "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors',
    '-vet-packages:phantomwing_a003'
)
$pt = Start-Process -FilePath $OdinExe -ArgumentList $tFlags -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput $tOut -RedirectStandardError $tErr
Write-Output (Get-Content -Raw $tOut)
if ($pt.ExitCode -ne 0) { throw "odin test failed ($($pt.ExitCode)):`n$(Get-Content -Raw $tErr)" }

# 3. Build CLI executable
$exe  = Join-Path $TargetRoot 'phantomwing_a003.exe'
$bOut = Join-Path $TargetRoot 'build.stdout.txt'
$bErr = Join-Path $TargetRoot 'build.stderr.txt'
$bFlags = @(
    'build', "`"$(Join-Path $Root 'cli')`"", "-out:`"$exe`"",
    "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors',
    '-vet-packages:main'
)
$pb = Start-Process -FilePath $OdinExe -ArgumentList $bFlags -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput $bOut -RedirectStandardError $bErr
if ($pb.ExitCode -ne 0) { throw "Build failed ($($pb.ExitCode)):`n$(Get-Content -Raw $bOut)`n$(Get-Content -Raw $bErr)" }
Write-Output "BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

# 4. Dual-pass determinism RUN-01 == RUN-02
$r1 = Join-Path $TargetRoot 'run1'
$r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1, $r2 | Out-Null
& $exe $r1
if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed" }
& $exe $r2
if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed" }

foreach ($fn in @('PW-A003-RECEIPT.json', 'PW-A003-5WIRE.csv', 'PW-A003-6WIRE.csv')) {
    $h1 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r1 $fn)).Hash.ToLower()
    $h2 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r2 $fn)).Hash.ToLower()
    if ($h1 -ne $h2) { throw "DETERMINISM MISMATCH on ${fn}: $h1 vs $h2" }
    Copy-Item -Force -LiteralPath (Join-Path $r1 $fn) -Destination (Join-Path $TargetRoot $fn)
    Write-Output "DET_OK $fn sha256=$h1"
}
Copy-Item -Force -LiteralPath (Join-Path $r1 'PW-A003-TIMING.json') -Destination (Join-Path $TargetRoot 'PW-A003-TIMING.json')

# 5. Independent Python oracle verification
$vOut = & $PythonExe @('-B', (Join-Path $Root 'oracles\verify_pw_a003.py'), $TargetRoot, $pwRoot, $a002Rec)
$vCode = $LASTEXITCODE
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'PW-A003-ORACLE-VERIFY.json'), ($vOut -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Output ($vOut -join "`n")
if ($vCode -ne 0) { throw "Oracle verifier reported failures (exit=$vCode)!" }
