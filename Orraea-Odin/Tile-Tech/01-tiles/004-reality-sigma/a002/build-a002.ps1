param(
    [string]$TargetRoot = 'C:\orraea-odin-target\reality-sigma\a002'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$A002Root = $PSScriptRoot
$RsRoot   = Split-Path -Parent $A002Root
$Orraea   = Split-Path -Parent $RsRoot
$OdinExe  = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$gwSrc    = Join-Path $Orraea 'glasswing-tempest-a002\src'
$cbwaSrc  = Join-Path $Orraea 'cbwa-v2\src'
$mnSrc    = Join-Path $Orraea 'mnemosyne-bc01\src'
$kitSrc   = Join-Path $Orraea 'kitsune-fst\src'
New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# Static hygiene on a002/main.odin (zero do; zero floats in organism computation — main.odin only uses f64 for ns timing!)
$doHits = 0
$lines = Get-Content -LiteralPath (Join-Path $A002Root 'main.odin')
for ($i = 0; $i -lt $lines.Count; $i++) {
    $raw = ($lines[$i] -replace '//.*$', '')
    $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
    if ($noStr -match '\bdo\b') { Write-Output "DO_HIT:$($i+1): $raw"; $doHits++ }
}
if ($doHits -ne 0) { throw "Zero-do failed ($doHits)" }
Write-Output "A002_HYGIENE do_hits=0"

# Snapshot frozen glasswing-tempest-a002 source hashes pre-build
$gwPre = (Get-ChildItem -LiteralPath $gwSrc -Filter '*.odin' -File | Sort-Object Name | ForEach-Object {
    "$($_.Name)=$((Get-FileHash -Algorithm SHA256 -LiteralPath $_.FullName).Hash.ToLower())"
}) -join "`n"

$exe = Join-Path $TargetRoot 'sigma_a002.exe'
$bOut = Join-Path $TargetRoot 'build.stdout.txt'
$bErr = Join-Path $TargetRoot 'build.stderr.txt'
$flags = @(
    'build', "`"$A002Root`"", "-out:`"$exe`"",
    "-collection:gw=`"$gwSrc`"", "-collection:cbwa=`"$cbwaSrc`"",
    "-collection:mn=`"$mnSrc`"", "-collection:kitsune=`"$kitSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access',
    '-warnings-as-errors', '-vet-packages:main'
)
$p = Start-Process -FilePath $OdinExe -ArgumentList $flags -WorkingDirectory $A002Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput $bOut -RedirectStandardError $bErr
if ($p.ExitCode -ne 0) { throw "Build failed ($($p.ExitCode)):`n$(Get-Content -Raw $bOut)`n$(Get-Content -Raw $bErr)" }
Write-Output "BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

# Run & verify determinism (note: timing fields excluded from hash compare; numeric sections compared exact!)
$r1 = Join-Path $TargetRoot 'REALITY-SIGMA-A002-RESULTS.json'
$r2 = Join-Path $TargetRoot 'REALITY-SIGMA-A002-RESULTS-R2.json'
$t0 = [System.Diagnostics.Stopwatch]::StartNew()
& $exe $r1
if ($LASTEXITCODE -ne 0) { throw "Run 1 failed ($LASTEXITCODE)" }
$t0.Stop()
Write-Output "RUN1_OK ($([math]::Round($t0.Elapsed.TotalSeconds, 3))s)"
& $exe $r2
if ($LASTEXITCODE -ne 0) { throw "Run 2 failed ($LASTEXITCODE)" }

# Verify exact deterministic equality on all non-timing fields!
$pyDet = & $PythonExe @('-B', '-c', "import json,sys; a=json.loads(open(sys.argv[1]).read()); b=json.loads(open(sys.argv[2]).read()); a['horizon_1m_a8_clean_t3'].pop('elapsed_ms',None); b['horizon_1m_a8_clean_t3'].pop('elapsed_ms',None); [a['glasswing_bus_64'].pop(k,None) for k in ('gw_ns_per_tick','sigma_ns_per_tick')]; [b['glasswing_bus_64'].pop(k,None) for k in ('gw_ns_per_tick','sigma_ns_per_tick')]; assert a==b, 'DETERMINISM MISMATCH'; print('DET_EXACT_MATCH=true')", $r1, $r2)
if ($LASTEXITCODE -ne 0) { throw "Determinism check failed: $pyDet" }
Write-Output $pyDet

# Snapshot frozen glasswing-tempest-a002 post-run
$gwPost = (Get-ChildItem -LiteralPath $gwSrc -Filter '*.odin' -File | Sort-Object Name | ForEach-Object {
    "$($_.Name)=$((Get-FileHash -Algorithm SHA256 -LiteralPath $_.FullName).Hash.ToLower())"
}) -join "`n"
if ($gwPre -ne $gwPost) { throw 'FROZEN GLASSWING MODIFIED!' }
Write-Output 'GLASSWING_FROZEN_CUSTODY=VERIFIED_UNCHANGED'

# Clean-room Python verifier
$vOut = & $PythonExe @('-B', (Join-Path $A002Root 'verify_a002.py'), $r1)
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'REALITY-SIGMA-A002-ORACLE-VERIFY.json'), ($vOut -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Output ($vOut -join "`n")
