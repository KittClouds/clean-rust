param([string]$TargetRoot = 'C:\orraea-odin-target\novelty\a001')
$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$Root = $PSScriptRoot; $Orraea = Split-Path -Parent $Root
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$kitRoot = Join-Path $Orraea 'kitsune-fst\src'
$kitW2   = Join-Path $Orraea 'orraea-eyes\wave2_bedrock\kitsune-fst\src'
$Attempts = Join-Path $Root 'attempts\a001'
New-Item -ItemType Directory -Force -Path $TargetRoot, $Attempts | Out-Null

# 1. Hygiene check: 0 `do` across all Novelty files; 0 floats in core integer files!
$d=0; $cf=0
$zeroFloatFiles = @('nov_types.odin','nov_translation_table.odin','nov_authority_store.odin','nov_chassis.odin','nov_orchard.odin','nov_adapters.odin')
foreach ($sub in @('src','cli_a001','wave2_dll')) {
    Get-ChildItem -LiteralPath (Join-Path $Root $sub) -Filter '*.odin' | ForEach-Object {
        $isZF = ($zeroFloatFiles -contains $_.Name)
        $lines = Get-Content -LiteralPath $_.FullName
        for ($i=0; $i -lt $lines.Count; $i++) {
            $raw = ($lines[$i] -replace '//.*$','') -replace '"([^"\\]|\\.)*"','""'
            if ($raw -match '\bdo\b') { Write-Output "DO:$($_.Name):$($i+1)"; $d++ }
            if ($isZF -and ($raw -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b')) { Write-Output "FLOAT:$($_.Name):$($i+1)"; $cf++ }
        }
    }
}
Write-Output "NOV_HYGIENE do_hits=$d core_float_hits=$cf"
if ($d -ne 0 -or $cf -ne 0) { throw "Hygiene failed!" }

# 2. Build Wave-2 Ocelli DLL FIRST!
$dll = Join-Path $TargetRoot 'novelty_wave2_eyes.dll'
$pd = Start-Process -FilePath $OdinExe -ArgumentList @(
    'build',"`"$(Join-Path $Root 'wave2_dll')`"",'-build-mode:dll',"-out:`"$dll`"",
    "-collection:root=`"$Orraea`"", "-collection:kitsune=`"$kitW2`"",
    '-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors','-vet-packages:novelty_wave2_eyes'
) -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'dll.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'dll.err.txt')
if ($pd.ExitCode -ne 0) { throw "Wave-2 DLL build failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'dll.err.txt'))" }
Write-Output "NOV_W2_DLL_OK bytes=$((Get-Item -LiteralPath $dll).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $dll).Hash.ToLower())"

# 3. Run unit tests (in TargetRoot so DLL resolves!)
$tExe = Join-Path $TargetRoot 'nov_test.exe'
$pt = Start-Process -FilePath $OdinExe -ArgumentList @(
    'test',"`"$(Join-Path $Root 'src')`"", "-out:`"$tExe`"", '-keep-executable',
    "-collection:root=`"$Orraea`"", "-collection:kitsune=`"$kitRoot`"",
    '-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors','-vet-packages:novelty'
) -WorkingDirectory $TargetRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'test.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'test.err.txt')
if ($pt.ExitCode -ne 0) { throw "odin test failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'test.err.txt'))" }
Write-Output (Get-Content -Raw (Join-Path $TargetRoot 'test.err.txt'))

# 4. Build CLI executable
$exe = Join-Path $TargetRoot 'novelty_a001.exe'
$pb = Start-Process -FilePath $OdinExe -ArgumentList @(
    'build',"`"$(Join-Path $Root 'cli_a001')`"", "-out:`"$exe`"",
    "-collection:root=`"$Orraea`"", "-collection:kitsune=`"$kitRoot`"",
    '-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors','-vet-packages:main'
) -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'build.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'build.err.txt')
if ($pb.ExitCode -ne 0) { throw "CLI build failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'build.err.txt'))" }
Write-Output "NOV_BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

# 5. Double-run deterministic dual replay check!
$r1 = Join-Path $TargetRoot 'run1'; $r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1,$r2 | Out-Null
& $exe $r1; if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed" }
& $exe $r2; if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed" }
foreach ($fn in @('NOV-A001-RECEIPT.json','NOV-A001-GATE-LEDGER.json','NOV-A001-ADAPTER-MATRIX.json','GENESIS-MANIFEST.json','NOV-A001-PER-SEED-DEV.csv','NOV-A001-PER-SEED-HOLDOUT.csv')) {
    $h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 $fn)).Hash.ToLower()
    $h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 $fn)).Hash.ToLower()
    if ($h1 -ne $h2) { throw "DET MISMATCH on $fn" }
    Copy-Item -Force (Join-Path $r1 $fn) (Join-Path $Attempts $fn)
}
Copy-Item -Force (Join-Path $r1 'NOV-A001-BENCH.csv') (Join-Path $Attempts 'NOV-A001-BENCH.csv')
Write-Output "NOV_DET_OK all_6_files_identical receipt_sha256=$((Get-FileHash -Algorithm SHA256 (Join-Path $Attempts 'NOV-A001-RECEIPT.json')).Hash.ToLower())"

# 6. Fresh OS Child-Process Cold-H 0x00020500 Restoration at H0 / H1 / H32 + Refusals!
$cdir = Join-Path $TargetRoot 'cold_h_whole'
Write-Output (& $exe --cold-write $cdir)
if ($LASTEXITCODE -ne 0) { throw "cold-write failed" }
foreach ($hz in @(0,1,32)) {
    Write-Output (& $exe --cold-step $cdir $hz)
    if ($LASTEXITCODE -ne 0) { throw "cold-step H$hz failed" }
}
foreach ($bad in @('wrong_schema','stale_writer','partial_commit')) {
    Write-Output (& $exe --cold-bad $cdir $bad)
    if ($LASTEXITCODE -ne 0) { throw "cold-bad $bad failed" }
}
$corDir = Join-Path $TargetRoot 'cold_h_corrupt'
if (Test-Path $corDir) { Remove-Item -Recurse -Force $corDir }
Copy-Item -Recurse -Force $cdir $corDir
$bp = Join-Path $corDir 'gen_0000.cold_H.bin'
$by = [System.IO.File]::ReadAllBytes($bp); $by[$by.Length - 17] = $by[$by.Length - 17] -bxor 0x55; [System.IO.File]::WriteAllBytes($bp, $by)
Write-Output (& $exe --cold-bad $corDir 'byteflip')
if ($LASTEXITCODE -ne 0) { throw "cold-bad byteflip failed" }

Get-Content -Raw (Join-Path $Attempts 'NOV-A001-GATE-LEDGER.json')
Get-Content -Raw (Join-Path $Attempts 'NOV-A001-RECEIPT.json')
Get-Content -Raw (Join-Path $Attempts 'NOV-A001-BENCH.csv')
