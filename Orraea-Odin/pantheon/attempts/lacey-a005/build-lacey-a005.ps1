param(
    [string]$TargetRoot = 'C:\orraea-odin-target\pantheon\runs\lacey-a005'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$AttemptDir = $PSScriptRoot
$PantheonDir = Split-Path -Parent (Split-Path -Parent $AttemptDir)
$OrraeaDir  = Split-Path -Parent $PantheonDir
$OdinExe    = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$kitsuneCol = "-collection:kitsune=$(Join-Path $OrraeaDir 'kitsune-fst\src')"
New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# Strict hygiene: zero-float & zero-do everywhere; zero-div/mod in core src/!
$doHits = 0; $floatHits = 0; $divHits = 0
$floatRx = '\b(f16|f32|f64|complex64|complex128|math\.sqrt|math\.sin|math\.cos|math\.log|math\.exp|math\.pow)\b'
foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $AttemptDir 'src'), (Join-Path $AttemptDir 'cli'), (Join-Path $AttemptDir 'wave2_witness') -Filter '*.odin' -File)) {
    $isSrc = ($f.Directory.Name -eq 'src')
    $lines = Get-Content -LiteralPath $f.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\bdo\b') { Write-Host "DO_HIT $($f.Name):$($i+1): $raw"; $doHits++ }
        if ($noStr -match $floatRx) { Write-Host "FLOAT_HIT $($f.Name):$($i+1): $raw"; $floatHits++ }
        if ($isSrc -and $noStr -match '(\s/\s|\s%\s|/=|%=)') { Write-Host "DIV_HIT $($f.Name):$($i+1): $raw"; $divHits++ }
    }
}
Write-Output "LACEY_A005_HYGIENE float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits"
if ($doHits -ne 0 -or $floatHits -ne 0 -or $divHits -ne 0) {
    throw "Hygiene failed: do=$doHits float=$floatHits src_div=$divHits"
}

$exe1 = Join-Path $TargetRoot 'pantheon_lacey_a005.exe'
$exe2 = Join-Path $TargetRoot 'pantheon_lacey_a005_witness.exe'
$f1 = @('build', (Join-Path $AttemptDir 'cli'), "-out:$exe1", '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors', '-vet-packages:main,lacey_a005', $kitsuneCol)
& $OdinExe @f1
if ($LASTEXITCODE -ne 0) { throw "W1 build failed ($LASTEXITCODE)" }
Write-Output "BUILD_W1_OK bytes=$((Get-Item -LiteralPath $exe1).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe1).Hash.ToLower())"

$f2 = @('build', (Join-Path $AttemptDir 'wave2_witness'), "-out:$exe2", '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors', '-vet-packages:main,lacey_a005', $kitsuneCol)
& $OdinExe @f2
if ($LASTEXITCODE -ne 0) { throw "Witness build failed ($LASTEXITCODE)" }
Write-Output "BUILD_WITNESS_OK bytes=$((Get-Item -LiteralPath $exe2).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe2).Hash.ToLower())"

& $exe1
if ($LASTEXITCODE -ne 0) { throw "W1 run failed ($LASTEXITCODE)" }
Write-Output "W1_RUN_OK"
