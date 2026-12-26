param([string]$TargetRoot = 'C:\orraea-odin-target\uni\a001')
$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$Root = $PSScriptRoot; $Orraea = Split-Path -Parent $Root
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$cbwaSrc = Join-Path $Orraea 'cbwa-v2\src'; $mnSrc = Join-Path $Orraea 'mnemosyne-bc01\src'; $kitSrc = Join-Path $Orraea 'kitsune-fst\src'
$Attempts = Join-Path $Root 'attempts\a001'
New-Item -ItemType Directory -Force -Path $TargetRoot, $Attempts | Out-Null

# 1. Pre-check: Frozen Original Seeker (mallabor) 10/10 immutable!
$mlMan = Get-Content -Raw (Join-Path $Orraea 'mallabor\attempts\a001\MALLABOR-A001-SOURCE-MANIFEST.json') | ConvertFrom-Json
$preFail = 0
foreach ($e in $mlMan.source_files) {
    $fp = Join-Path (Split-Path -Parent $Orraea) ($e.path -replace '/','\')
    $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $fp).Hash.ToLower()
    if ($h -ne $e.sha256) { Write-Output "FROZEN_DRIFT_PRE:$($e.path)"; $preFail++ }
}
Write-Output "MALLABOR_FROZEN_PRE ok=$($mlMan.source_files.Count - $preFail)/$($mlMan.source_files.Count)"
if ($preFail -ne 0) { throw "Frozen mallabor pre-check failed!" }

# 2. Strict Hygiene + Zero Sibling Imports + Zero Reality Sigma Imports!
$f=0; $d=0; $b=0; $sib=0; $sig=0
$sigmaBan = '\b(synapse|act|attention|chronocyte|crossbar|homeostasis|boundary|holo|credit|docalc|forage|hepar|glasswing|chronospindle|prism|phantomwing|spectre|aether_mnemosyne|vitalis|axon|dendrite)\b'
Get-ChildItem -Recurse -LiteralPath $Root -Filter '*.odin' | ForEach-Object {
    $isTile = $_.Directory.Name -like 'tile_w*'
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i=0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$','')
        $code = $raw -replace '"([^"\\]|\\.)*"','""'
        if ($code -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { Write-Output "FLOAT:$($_.Name):$($i+1)"; $f++ }
        if ($code -match '\bdo\b') { Write-Output "DO:$($_.Name):$($i+1)"; $d++ }
        if ($code -match '\b(bright_eye|alpha_eye|physical_eye|dynamic_eye)\b') { Write-Output "BRIGHT:$($_.Name):$($i+1)"; $b++ }
        if ($raw -match '^\s*import\b') {
            if ($raw -match $sigmaBan) { Write-Output "SIGMA_IMPORT:$($_.Name):$($i+1): $raw"; $sig++ }
            if ($isTile -and ($raw -match 'tile_w[0-9]|backplane|mallabor|broodmother|jesternomics|phase-warper')) { Write-Output "SIBLING_IMPORT:$($_.Name):$($i+1): $raw"; $sib++ }
        }
    }
}
Write-Output "UNI_HYGIENE float_hits=$f do_hits=$d bright_eye_hits=$b sibling_imports=$sib sigma_imports=$sig"
if ($f -ne 0 -or $d -ne 0 -or $b -ne 0 -or $sib -ne 0 -or $sig -ne 0) { throw "Hygiene/Isolation failed!" }

# 3. Build & run uni_tiled_seeker_a001.exe
$exe = Join-Path $TargetRoot 'uni_tiled_seeker_a001.exe'
$pb = Start-Process -FilePath $OdinExe -ArgumentList @('build',"`"$(Join-Path $Root 'cli_a001')`"", "-out:`"$exe`"", "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"", '-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors','-vet-packages:main') -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'build.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'build.err.txt')
if ($pb.ExitCode -ne 0) { throw "build failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'build.err.txt'))" }
Write-Output "UNI_BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

# 4. Double-run determinism
$r1 = Join-Path $TargetRoot 'run1'; $r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1,$r2 | Out-Null
& $exe $r1; if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed exit=$LASTEXITCODE" }
& $exe $r2; if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed exit=$LASTEXITCODE" }
$h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 'UNI-A001-RECEIPT.json')).Hash.ToLower()
$h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 'UNI-A001-RECEIPT.json')).Hash.ToLower()
if ($h1 -ne $h2) { throw "DET MISMATCH" }
Copy-Item -Force (Join-Path $r1 'UNI-A001-RECEIPT.json') (Join-Path $Attempts 'UNI-A001-RECEIPT.json')
Copy-Item -Force (Join-Path $r1 'UNI-A001-BENCH.csv') (Join-Path $Attempts 'UNI-A001-BENCH.csv')
Write-Output "UNI_DET_OK UNI-A001-RECEIPT.json sha256=$h1"

# 5. Cold-H persistence (H=0, 1, 32) + tamper + byte-flip refusal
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
Write-Output "UNI_COLD_BYTEFLIP_REFUSED exit=$($pc.ExitCode)"

# 6. Post-check: Frozen Original Seeker STILL 10/10 immutable!
$postFail = 0
foreach ($e in $mlMan.source_files) {
    $fp = Join-Path (Split-Path -Parent $Orraea) ($e.path -replace '/','\')
    $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $fp).Hash.ToLower()
    if ($h -ne $e.sha256) { Write-Output "FROZEN_DRIFT_POST:$($e.path)"; $postFail++ }
}
Write-Output "MALLABOR_FROZEN_POST ok=$($mlMan.source_files.Count - $postFail)/$($mlMan.source_files.Count)"
if ($postFail -ne 0) { throw "Frozen mallabor post-check failed!" }

Get-Content -Raw (Join-Path $Attempts 'UNI-A001-RECEIPT.json')
Get-Content -Raw (Join-Path $Attempts 'UNI-A001-BENCH.csv')
