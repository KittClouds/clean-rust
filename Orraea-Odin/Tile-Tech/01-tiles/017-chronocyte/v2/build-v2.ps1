param([string]$TargetRoot = 'C:\orraea-odin-target\chronocyte\v2')
$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$V2Root = $PSScriptRoot; $Root = Split-Path -Parent $V2Root; $Orraea = Split-Path -Parent $Root
$Attempts = Join-Path $Root 'attempts\v2'; $OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$cbwaSrc = Join-Path $Orraea 'cbwa-v2\src'; $mnSrc = Join-Path $Orraea 'mnemosyne-bc01\src'; $kitSrc = Join-Path $Orraea 'kitsune-fst\src'
New-Item -ItemType Directory -Force -Path $TargetRoot, $Attempts | Out-Null
$f=0;$d=0;$b=0
Get-ChildItem -LiteralPath $V2Root -Filter '*.odin' | ForEach-Object {
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i=0;$i -lt $lines.Count;$i++) {
        $raw = ($lines[$i] -replace '//.*$','') -replace '"([^"\\]|\\.)*"','""'
        if ($raw -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { $f++ }
        if ($raw -match '\bdo\b') { $d++ }
        if ($raw -match '\b(bright_eye|alpha_eye|physical_eye|dynamic_eye)\b') { $b++ }
    }
}
Write-Output "CHR_V2_HYGIENE float_hits=$f do_hits=$d bright_eye_hits=$b"
if ($f -ne 0 -or $d -ne 0 -or $b -ne 0) { throw "V2 Hygiene failed!" }
$exe = Join-Path $TargetRoot 'chronocyte_v2.exe'
$pb = Start-Process -FilePath $OdinExe -ArgumentList @('build',"`"$V2Root`"", "-out:`"$exe`"", "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"", '-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors','-vet-packages:main') -WorkingDirectory $V2Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'build.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'build.err.txt')
if ($pb.ExitCode -ne 0) { throw "V2 build failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'build.err.txt'))" }
Write-Output "CHR_V2_BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"
$r1 = Join-Path $TargetRoot 'run1'; $r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1,$r2 | Out-Null
& $exe $r1; if ($LASTEXITCODE -ne 0) { throw "r1 fail" }
& $exe $r2; if ($LASTEXITCODE -ne 0) { throw "r2 fail" }
$h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 'CHR-V2-RECEIPT.json')).Hash.ToLower()
$h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 'CHR-V2-RECEIPT.json')).Hash.ToLower()
if ($h1 -ne $h2) { throw "DET mismatch" }
Copy-Item -Force (Join-Path $r1 'CHR-V2-RECEIPT.json') (Join-Path $Attempts 'CHR-V2-RECEIPT.json')
Copy-Item -Force (Join-Path $r1 'CHR-V2-BENCH.csv') (Join-Path $Attempts 'CHR-V2-BENCH.csv')
Write-Output "CHR_V2_DET_OK CHR-V2-RECEIPT.json sha256=$h1"
Get-Content -Raw (Join-Path $Attempts 'CHR-V2-RECEIPT.json')
Get-Content -Raw (Join-Path $Attempts 'CHR-V2-BENCH.csv')
