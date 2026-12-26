param(
    [string]$TargetRoot = 'C:\orraea-odin-target\spectre\v2'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$V2Root    = $PSScriptRoot
$SpRoot    = Split-Path -Parent $V2Root
$Orraea    = Split-Path -Parent $SpRoot
$cbwaSrc   = Join-Path $Orraea 'cbwa-v2\src'
$mnSrc     = Join-Path $Orraea 'mnemosyne-bc01\src'
$kitSrc    = Join-Path $Orraea 'kitsune-fst\src'
$OdinExe   = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# Static hygiene: zero float, zero do
$floatHits = 0; $doHits = 0
$lines = Get-Content -LiteralPath (Join-Path $V2Root 'sp_v2.odin')
for ($i = 0; $i -lt $lines.Count; $i++) {
    $raw = ($lines[$i] -replace '//.*$', '')
    $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
    if ($noStr -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { Write-Output "FLOAT_HIT:$($i+1): $raw"; $floatHits++ }
    if ($noStr -match '\bdo\b') { Write-Output "DO_HIT:$($i+1): $raw"; $doHits++ }
}
Write-Output "SP_V2_HYGIENE float_hits=$floatHits do_hits=$doHits"
if ($floatHits -ne 0 -or $doHits -ne 0) { throw "v2 hygiene failed" }

$exe  = Join-Path $TargetRoot 'sp_v2.exe'
$bOut = Join-Path $TargetRoot 'build.out.txt'
$bErr = Join-Path $TargetRoot 'build.err.txt'
$flags = @(
    'build', "`"$V2Root`"", "-out:`"$exe`"",
    "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors',
    '-vet-packages:main'
)
$p = Start-Process -FilePath $OdinExe -ArgumentList $flags -WorkingDirectory $V2Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput $bOut -RedirectStandardError $bErr
if ($p.ExitCode -ne 0) { throw "v2 build failed ($($p.ExitCode)):`n$(Get-Content -Raw $bOut)`n$(Get-Content -Raw $bErr)" }
Write-Output "V2_BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

$r1 = Join-Path $TargetRoot 'run1'
$r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1, $r2 | Out-Null
& $exe $r1
if ($LASTEXITCODE -ne 0) { throw "v2 run1 failed" }
& $exe $r2
if ($LASTEXITCODE -ne 0) { throw "v2 run2 failed" }

$h1 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r1 'SP-V2-RECEIPT.json')).Hash.ToLower()
$h2 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r2 'SP-V2-RECEIPT.json')).Hash.ToLower()
if ($h1 -ne $h2) { throw "v2 determinism mismatch: $h1 vs $h2" }
Copy-Item -Force -LiteralPath (Join-Path $r1 'SP-V2-RECEIPT.json') -Destination (Join-Path $TargetRoot 'SP-V2-RECEIPT.json')
Copy-Item -Force -LiteralPath (Join-Path $r1 'SP-V2-SCALING-SIDECAR.json') -Destination (Join-Path $TargetRoot 'SP-V2-SCALING-SIDECAR.json')
Write-Output "V2_DET_OK SP-V2-RECEIPT.json sha256=$h1"

$vOut = & $PythonExe @('-B', (Join-Path $V2Root 'verify_v2.py'), $TargetRoot)
$vCode = $LASTEXITCODE
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'SP-V2-ORACLE-VERIFY.json'), ($vOut -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Output ($vOut -join "`n")
if ($vCode -ne 0) { throw "v2 oracle failed ($vCode)" }
