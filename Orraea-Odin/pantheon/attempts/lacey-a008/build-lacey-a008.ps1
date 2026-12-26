param(
    [string]$TargetRoot = 'C:\orraea-odin-target\pantheon\runs\lacey-a008'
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
foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $AttemptDir 'src'), (Join-Path $AttemptDir 'cli') -Filter '*.odin' -File)) {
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
Write-Output "LACEY_A008_HYGIENE float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits"
if ($doHits -ne 0 -or $floatHits -ne 0 -or $divHits -ne 0) {
    throw "Hygiene failed: do=$doHits float=$floatHits src_div=$divHits"
}

$testExe = Join-Path $TargetRoot 'lacey_a008_tests.exe'
$targs = @('test', (Join-Path $AttemptDir 'tests'), "-out:$testExe", '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors', '-vet-packages:lacey_a008,lacey_a008_tests', $kitsuneCol)
& $OdinExe @targs
if ($LASTEXITCODE -ne 0) { throw "a008 tests failed ($LASTEXITCODE)" }
Write-Output "TESTS_A008_OK"

$exe = Join-Path $TargetRoot 'pantheon_lacey_a008.exe'
$args = @('build', (Join-Path $AttemptDir 'cli'), "-out:$exe", '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors', '-vet-packages:main,lacey_a008', $kitsuneCol)
& $OdinExe @args
if ($LASTEXITCODE -ne 0) { throw "a008 build failed ($LASTEXITCODE)" }
Write-Output "BUILD_A008_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"
