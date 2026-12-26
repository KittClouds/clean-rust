param(
    [string]$TargetRoot = 'C:\orraea-odin-target\synapse\v2'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$V2Root    = $PSScriptRoot
$SynRoot   = Split-Path -Parent $V2Root
$Orraea    = Split-Path -Parent $SynRoot
$OdinExe   = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$cbwaSrc   = Join-Path $Orraea 'cbwa-v2\src'
$mnSrc     = Join-Path $Orraea 'mnemosyne-bc01\src'
$kitSrc    = Join-Path $Orraea 'kitsune-fst\src'
$Attempts  = Join-Path $SynRoot 'attempts\v2'

New-Item -ItemType Directory -Force -Path $TargetRoot, $Attempts | Out-Null

# Hygiene scan
$floatHits = 0; $doHits = 0
Get-ChildItem -LiteralPath $V2Root -Filter '*.odin' | ForEach-Object {
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { Write-Output "FLOAT_HIT:$($_.Name):$($i+1): $raw"; $floatHits++ }
        if ($noStr -match '\bdo\b') { Write-Output "DO_HIT:$($_.Name):$($i+1): $raw"; $doHits++ }
    }
}
Write-Output "SYN_V2_HYGIENE float_hits=$floatHits do_hits=$doHits"
if ($floatHits -ne 0 -or $doHits -ne 0) { throw "V2 hygiene failed!" }

$exe  = Join-Path $TargetRoot 'syn_v2.exe'
$bOut = Join-Path $TargetRoot 'build.stdout.txt'
$bErr = Join-Path $TargetRoot 'build.stderr.txt'
$bFlags = @(
    'build', "`"$V2Root`"", "-out:`"$exe`"",
    "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors',
    '-vet-packages:main'
)
$pb = Start-Process -FilePath $OdinExe -ArgumentList $bFlags -WorkingDirectory $SynRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $bOut -RedirectStandardError $bErr
if ($pb.ExitCode -ne 0) { throw "V2 Build failed ($($pb.ExitCode)):`n$(Get-Content -Raw $bOut)`n$(Get-Content -Raw $bErr)" }
Write-Output "BUILD_V2_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

& $exe $TargetRoot
if ($LASTEXITCODE -ne 0) { throw "V2 execution failed!" }
Copy-Item -Force -LiteralPath (Join-Path $TargetRoot 'SYN-V2-RECEIPT.json') -Destination (Join-Path $Attempts 'SYN-V2-RECEIPT.json')

$vOut = & $PythonExe @('-B', (Join-Path $V2Root 'verify_v2.py'), $TargetRoot)
$vCode = $LASTEXITCODE
$vText = ($vOut -join "`n") + "`n"
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'SYN-V2-ORACLE-VERIFY.json'), $vText, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText((Join-Path $Attempts 'SYN-V2-ORACLE-VERIFY.json'), $vText, [System.Text.UTF8Encoding]::new($false))
Write-Output $vText
if ($vCode -ne 0) { throw "V2 Oracle failed ($vCode)!" }
