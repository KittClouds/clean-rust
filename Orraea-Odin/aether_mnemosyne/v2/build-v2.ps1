param(
    [string]$TargetRoot = 'C:\orraea-odin-target\aether_mnemosyne\v2'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$V2Root = $PSScriptRoot
$AmRoot = Split-Path -Parent $V2Root
$Orraea = Split-Path -Parent $AmRoot
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$cbwaSrc = Join-Path $Orraea 'cbwa-v2\src'
$mnSrc   = Join-Path $Orraea 'mnemosyne-bc01\src'
$kitSrc  = Join-Path $Orraea 'kitsune-fst\src'

New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# Hygiene scan
$fHits = 0; $dHits = 0
Get-ChildItem -LiteralPath $V2Root -Filter '*.odin' | ForEach-Object {
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { $fHits++ }
        if ($noStr -match '\bdo\b') { $dHits++ }
    }
}
Write-Output "AM_V2_HYGIENE float_hits=$fHits do_hits=$dHits"
if ($fHits -ne 0 -or $dHits -ne 0) { throw "v2 hygiene failed!" }

$exe = Join-Path $TargetRoot 'am_v2.exe'
$pb = Start-Process -FilePath $OdinExe -ArgumentList @(
    'build', "`"$V2Root`"", "-out:`"$exe`"",
    "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors',
    '-vet-packages:main'
) -WorkingDirectory $V2Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'build.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'build.err.txt')
if ($pb.ExitCode -ne 0) { throw "v2 build failed: $(Get-Content -Raw (Join-Path $TargetRoot 'build.err.txt'))" }
Write-Output "V2_BUILD_OK bytes=$((Get-Item $exe).Length) sha256=$((Get-FileHash $exe -Algorithm SHA256).Hash.ToLower())"

$r1 = Join-Path $TargetRoot 'run1'; $r2 = Join-Path $TargetRoot 'run2'
& $exe $r1; if ($LASTEXITCODE -ne 0) { throw "v2 run1 failed" }
& $exe $r2; if ($LASTEXITCODE -ne 0) { throw "v2 run2 failed" }
$h1 = (Get-FileHash "$r1\AM-V2-RECEIPT.json" -Algorithm SHA256).Hash.ToLower()
$h2 = (Get-FileHash "$r2\AM-V2-RECEIPT.json" -Algorithm SHA256).Hash.ToLower()
if ($h1 -ne $h2) { throw "v2 determinism mismatch!" }
Copy-Item -Force "$r1\AM-V2-RECEIPT.json" "$TargetRoot\AM-V2-RECEIPT.json"
Write-Output "V2_DET_OK AM-V2-RECEIPT.json sha256=$h1"

$vOut = & python -B (Join-Path $V2Root 'verify_v2.py') $TargetRoot
$vc = $LASTEXITCODE
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'AM-V2-ORACLE-VERIFY.json'), ($vOut -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Output ($vOut -join "`n")
if ($vc -ne 0) { throw "v2 oracle failed!" }
