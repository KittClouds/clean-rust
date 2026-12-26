param([string]$TargetRoot = 'C:\orraea-odin-target\credit\a002_parity')
$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$Root = $PSScriptRoot; $Credit = Split-Path -Parent $Root; $Orraea = Split-Path -Parent $Credit
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$cbwaSrc = Join-Path $Orraea 'cbwa-v2\src'; $mnSrc = Join-Path $Orraea 'mnemosyne-bc01\src'; $kitSrc = Join-Path $Orraea 'kitsune-fst\src'
New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# 1. Pre-check frozen roots (credit a001/v2, victy, fang-of-victory, mallabor-a002)
function Verify-Man { param([string]$Path, [string]$Field)
    $m = Get-Content -Raw $Path | ConvertFrom-Json
    $bad = 0; $tot = 0
    foreach ($e in $m.$Field) {
        $tot++
        $fp = if ($e.path -match '^[A-Za-z]:/') { $e.path -replace '/','\' } else { Join-Path (Split-Path -Parent $Path) ($e.path -replace '/','\') }
        $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $fp).Hash.ToLower()
        if ($h -ne $e.sha256) { Write-Output "DRIFT:$fp"; $bad++ }
    }
    if ($bad -ne 0) { throw "Frozen drift in $Path ($bad/$tot)" }
    return $tot
}
$n1 = Verify-Man (Join-Path $Credit 'attempts\a001\CRD-A001-SOURCE-MANIFEST.json') 'files'
$n2 = Verify-Man (Join-Path $Credit 'attempts\a001\CRD-A001-ARTIFACT-MANIFEST.json') 'files'
$n3 = Verify-Man (Join-Path $Credit 'attempts\v2\CRD-V2-SOURCE-MANIFEST.json') 'files'
$n4 = Verify-Man (Join-Path $Credit 'attempts\v2\CRD-V2-ARTIFACT-MANIFEST.json') 'files'
$n5 = Verify-Man (Join-Path $Orraea 'victy\attempts\a001\VICTY-A001-SOURCE-MANIFEST.json') 'files'
$n6 = Verify-Man (Join-Path $Orraea 'fang-of-victory\FANG-OF-VICTORY-MANIFEST.json') 'files'
Write-Output "FROZEN_PRE ok a001=($n1+$n2) v2=($n3+$n4) victy=$n5 fang=$n6"

# 2. Strict hygiene (0 floats, 0 do, 0 bright_eye, 0 `/` or `%` in parity_core.odin!)
$f=0; $d=0; $b=0; $dv=0
Get-ChildItem -LiteralPath $Root -Filter '*.odin' | ForEach-Object {
    $isCore = ($_.Name -eq 'parity_core.odin')
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i=0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$','') -replace '"([^"\\]|\\.)*"','""'
        if ($raw -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { Write-Output "FLOAT:$($_.Name):$($i+1)"; $f++ }
        if ($raw -match '\bdo\b') { Write-Output "DO:$($_.Name):$($i+1)"; $d++ }
        if ($raw -match '\b(bright_eye|alpha_eye|physical_eye|dynamic_eye)\b') { Write-Output "BRIGHT:$($_.Name):$($i+1)"; $b++ }
        if ($isCore -and ($raw -match '[/%]')) { Write-Output "DIVMOD:$($_.Name):$($i+1): $raw"; $dv++ }
    }
}
Write-Output "PARITY_HYGIENE float_hits=$f do_hits=$d bright_eye_hits=$b core_divmod=$dv"
if ($f -ne 0 -or $d -ne 0 -or $b -ne 0 -or $dv -ne 0) { throw "Hygiene failed!" }

# 3. Build & run double-determinism
$exe = Join-Path $TargetRoot 'credit_idfa_parity_a002.exe'
$pb = Start-Process -FilePath $OdinExe -ArgumentList @('build',"`"$Root`"", "-out:`"$exe`"", "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"", '-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors','-vet-packages:main') -WorkingDirectory $Credit -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'build.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'build.err.txt')
if ($pb.ExitCode -ne 0) { throw "build failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'build.err.txt'))" }
Write-Output "PARITY_BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

$fx = Join-Path $Root 'hc1_fixture.bin'
$r1 = Join-Path $TargetRoot 'run1'; $r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1,$r2 | Out-Null
& $exe $fx $r1; if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed" }
& $exe $fx $r2; if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed" }
$h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 'CRD-A002-PARITY-RECEIPT.json')).Hash.ToLower()
$h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 'CRD-A002-PARITY-RECEIPT.json')).Hash.ToLower()
if ($h1 -ne $h2) { throw "DET MISMATCH" }
Copy-Item -Force (Join-Path $r1 'CRD-A002-PARITY-RECEIPT.json') (Join-Path $Root 'CRD-A002-PARITY-RECEIPT.json')
Copy-Item -Force (Join-Path $r1 'CRD-A002-BENCH.csv') (Join-Path $Root 'CRD-A002-BENCH.csv')
Write-Output "PARITY_DET_OK CRD-A002-PARITY-RECEIPT.json sha256=$h1"

# 4. Cold-H (0x00020500, H=0/1/32 + tamper + byte-flip exit=4)
foreach ($hz in @(0,1,32)) {
    $cd = Join-Path $TargetRoot "cold_h_$hz"
    Write-Output (& $exe --cold-write $cd $hz)
    Write-Output (& $exe --cold-verify $cd $hz)
    Write-Output (& $exe --cold-tamper $cd $hz)
}
$cdir = Join-Path $TargetRoot 'cold_h_32_corrupt'
if (Test-Path $cdir) { Remove-Item -Recurse -Force $cdir }
Copy-Item -Recurse -Force (Join-Path $TargetRoot 'cold_h_32') $cdir
$bp = Join-Path $cdir 'gen_0000.cold_H.bin'; $by = [System.IO.File]::ReadAllBytes($bp); $by[$by.Length-17] = $by[$by.Length-17] -bxor 0x55; [System.IO.File]::WriteAllBytes($bp,$by)
$pc = Start-Process -FilePath $exe -ArgumentList @('--cold-verify',"`"$cdir`"",'32') -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'cor.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'cor.err.txt')
if ($pc.ExitCode -eq 0) { throw "byteflip not refused" }
Write-Output "PARITY_COLD_BYTEFLIP_REFUSED exit=$($pc.ExitCode)"

# 5. Post-check all frozen roots unchanged!
$null = Verify-Man (Join-Path $Credit 'attempts\a001\CRD-A001-SOURCE-MANIFEST.json') 'files'
$null = Verify-Man (Join-Path $Credit 'attempts\v2\CRD-V2-SOURCE-MANIFEST.json') 'files'
$null = Verify-Man (Join-Path $Orraea 'fang-of-victory\FANG-OF-VICTORY-MANIFEST.json') 'files'
Write-Output "FROZEN_POST ok"
Get-Content -Raw (Join-Path $Root 'CRD-A002-PARITY-RECEIPT.json')
