param([string]$TargetRoot = 'C:\orraea-odin-target\frozen-python')
$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$FP = $PSScriptRoot
$Orraea = Split-Path -Parent $FP
$Parity = Join-Path $FP 'parity'
$FxDir = Join-Path $Parity 'fixtures'
$AttemptDir = Join-Path $Parity 'attempts\a001'
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$ColdDir = Join-Path $TargetRoot 'cold'
New-Item -ItemType Directory -Force -Path $TargetRoot, $FxDir, $AttemptDir, $ColdDir | Out-Null

# 1. Pre-check ALL frozen Odin roots!
$RepoRoot = Split-Path -Parent $Orraea
function Verify-Man { param([string]$Path, [string]$Field)
    $m = Get-Content -Raw $Path | ConvertFrom-Json
    $bad = 0; $tot = 0
    foreach ($e in $m.$Field) {
        $tot++
        $rel = $e.path -replace '/','\'
        $fp = if ($rel -match '^[A-Za-z]:\\') { $rel }
              elseif ($rel -match '^Orraea-Odin\\') { Join-Path $RepoRoot $rel }
              else { Join-Path (Split-Path -Parent $Path) $rel }
        $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $fp).Hash.ToLower()
        if ($h -ne $e.sha256) { Write-Output "DRIFT:$fp"; $bad++ }
    }
    if ($bad -ne 0) { throw "Frozen drift in $Path ($bad/$tot)" }
    return $tot
}
$nm1 = Verify-Man (Join-Path $Orraea 'mallabor\attempts\a001\MALLABOR-A001-SOURCE-MANIFEST.json') 'source_files'
$nm2 = Verify-Man (Join-Path $Orraea 'mallabor-a002\attempts\a002\MALLABOR-A002-SOURCE-MANIFEST.json') 'source_files'
$nf  = Verify-Man (Join-Path $Orraea 'fang-of-victory\FANG-OF-VICTORY-MANIFEST.json') 'files'
$nu  = Verify-Man (Join-Path $Orraea 'uni\attempts\a001\UNI-A001-SOURCE-MANIFEST.json') 'files'
$nv  = Verify-Man (Join-Path $Orraea 'victy\attempts\a001\VICTY-A001-SOURCE-MANIFEST.json') 'files'
Write-Output "FROZEN_PRE ok mallabor=$nm1 ml2=$nm2 fang=$nf uni=$nu victy=$nv"

# 2. Strict Python hygiene scan (0 float ops/types, 0 sibling tile imports in uni/ & victy/)
$floatHits = 0; $sibHits = 0
foreach ($pkg in @('seeker','fang','uni','victy')) {
    Get-ChildItem -Path (Join-Path $FP $pkg) -Recurse -Filter '*.py' | ForEach-Object {
        $lines = @(Get-Content -LiteralPath $_.FullName)
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $raw = ($lines[$i] -replace '#.*$','') -replace '"([^"\\]|\\.)*"','""' -replace "'([^'\\]|\\.)*'","''"
            if ($raw -match '\b(float|math\.|numpy|scipy|torch|random\.)\b' -or $raw -match '\b\d+\.\d+\b') {
                Write-Output "FLOAT:$($_.FullName):$($i+1): $raw"; $floatHits++
            }
            if ($_.FullName -match '\\tile_w\d_[^\\]+\\' -and $raw -match '^\s*(from|import)\s+.*tile_w\d_') {
                Write-Output "SIBLING:$($_.FullName):$($i+1): $raw"; $sibHits++
            }
        }
    }
}
Write-Output "FP_HYGIENE float_hits=$floatHits sibling_tile_imports=$sibHits"
if ($floatHits -ne 0 -or $sibHits -ne 0) { throw "Hygiene failed!" }

# 3. Build read-only Odin fixture exporter (outside frozen roots!)
$kitSrc = Join-Path $Orraea 'kitsune-fst\src'
$expExe = Join-Path $TargetRoot 'export_fixtures.exe'
$pb = Start-Process -FilePath $OdinExe -ArgumentList @(
    'build', "`"$Parity`"", "-out:`"$expExe`"",
    "-collection:kitsune=`"$kitSrc`"",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized',
    '-warnings-as-errors', '-vet-packages:main'
) -WorkingDirectory $Orraea -NoNewWindow -Wait -PassThru `
  -RedirectStandardOutput (Join-Path $TargetRoot 'exp.out.txt') `
  -RedirectStandardError (Join-Path $TargetRoot 'exp.err.txt')
if ($pb.ExitCode -ne 0) { throw "exporter build failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'exp.err.txt'))" }
Write-Output "EXP_BUILD_OK bytes=$((Get-Item -LiteralPath $expExe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $expExe).Hash.ToLower())"

# 4. Run Odin fixture exporter
& $expExe $FxDir $ColdDir
if ($LASTEXITCODE -ne 0) { throw "export_fixtures failed exit=$LASTEXITCODE" }

# 5. Run Python lockstep verifier twice (RUN-01 == RUN-02 byte-identical receipt!)
$r1 = Join-Path $TargetRoot 'run1'; $r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1, $r2 | Out-Null
python -I -B (Join-Path $Parity 'verify_parity.py') $FxDir $ColdDir $r1
if ($LASTEXITCODE -ne 0) { throw "Python RUN-01 failed" }
python -I -B (Join-Path $Parity 'verify_parity.py') $FxDir $ColdDir $r2
if ($LASTEXITCODE -ne 0) { throw "Python RUN-02 failed" }
$h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 'FROZEN-PY-PARITY-RECEIPT.json')).Hash.ToLower()
$h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 'FROZEN-PY-PARITY-RECEIPT.json')).Hash.ToLower()
if ($h1 -ne $h2) { throw "Python determinism mismatch: $h1 != $h2" }
Copy-Item -Force (Join-Path $r1 'FROZEN-PY-PARITY-RECEIPT.json') (Join-Path $AttemptDir 'FROZEN-PY-PARITY-RECEIPT.json')
Copy-Item -Force (Join-Path $r1 'FROZEN-PY-BENCH.csv') (Join-Path $AttemptDir 'FROZEN-PY-BENCH.csv')
Write-Output "FP_DET_OK FROZEN-PY-PARITY-RECEIPT.json sha256=$h1"

# 6. Cross-language Cold-H verification: Odin Uni & Odin Victy load Python-written Cold-H capsules!
$uniOdinExe = 'C:\orraea-odin-target\uni\a001\uni_tiled_seeker_a001.exe'
$vicOdinExe = 'C:\orraea-odin-target\victy\a001\victy_tiled_fang_a001.exe'
if (Test-Path $uniOdinExe) {
    Write-Output (& $uniOdinExe --cold-verify (Join-Path $ColdDir 'uni_py_cold') 0)
    if ($LASTEXITCODE -ne 0) { throw "Odin Uni failed to verify Python Cold-H!" }
}
if (Test-Path $vicOdinExe) {
    Write-Output (& $vicOdinExe --cold-verify-dir (Join-Path $ColdDir 'victy_py_cold'))
    if ($LASTEXITCODE -ne 0) { throw "Odin Victy failed to verify Python Cold-H!" }
    $pc = Start-Process -FilePath $vicOdinExe -ArgumentList @('--cold-verify-dir', "`"$(Join-Path $ColdDir 'victy_py_corrupt')`"") -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput (Join-Path $TargetRoot 'vcor.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'vcor.err.txt')
    if ($pc.ExitCode -eq 0) { throw "Odin Victy accepted corrupt Python Cold-H!" }
    Write-Output "ODIN_VICTY_CORRUPT_PY_REFUSED exit=$($pc.ExitCode)"
}

# 7. Verify zero __pycache__ polluted frozen packages
$pyc = @(Get-ChildItem -Path $FP -Recurse -Force -Include '__pycache__','*.pyc')
if ($pyc.Count -ne 0) { throw "Found pycache artifacts: $($pyc.FullName)" }

# 8. Post-check ALL frozen Odin roots unchanged!
$null = Verify-Man (Join-Path $Orraea 'mallabor\attempts\a001\MALLABOR-A001-SOURCE-MANIFEST.json') 'source_files'
$null = Verify-Man (Join-Path $Orraea 'mallabor-a002\attempts\a002\MALLABOR-A002-SOURCE-MANIFEST.json') 'source_files'
$null = Verify-Man (Join-Path $Orraea 'fang-of-victory\FANG-OF-VICTORY-MANIFEST.json') 'files'
$null = Verify-Man (Join-Path $Orraea 'uni\attempts\a001\UNI-A001-SOURCE-MANIFEST.json') 'files'
$null = Verify-Man (Join-Path $Orraea 'victy\attempts\a001\VICTY-A001-SOURCE-MANIFEST.json') 'files'
Write-Output "FROZEN_POST ok"
