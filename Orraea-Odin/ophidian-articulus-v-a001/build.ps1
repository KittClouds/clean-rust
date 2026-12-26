param(
    [string]$TargetRoot = 'C:\orraea-odin-target\ophidian-articulus-v-a001',
    [int]$Lives = 512
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$SrcRoot = $PSScriptRoot
$Orraea  = Split-Path -Parent $SrcRoot
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$kitSrc  = Join-Path $Orraea 'kitsune-fst\src'
$exe     = Join-Path $TargetRoot 'ophidian_articulus_v_a001.exe'
$r1      = Join-Path $TargetRoot 'run1'
$r2      = Join-Path $TargetRoot 'run2'

New-Item -ItemType Directory -Force -Path $TargetRoot, $r1, $r2 | Out-Null

Write-Output "[BUILD] Compiling OPHIDIAN ARTICULUS V -> $exe"
& $OdinExe build (Join-Path $SrcRoot 'cli') `
    "-out:$exe" `
    "-collection:kitsune=$kitSrc" `
    -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "Odin build failed ($LASTEXITCODE)" }
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower()
$size = (Get-Item -LiteralPath $exe).Length
Write-Output "[BUILD] PASS: $exe ($size B, SHA-256 $hash)"

Write-Output "[TEST] Running odin test"
& $OdinExe test (Join-Path $SrcRoot 'tests') `
    "-collection:kitsune=$kitSrc" `
    -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "Odin tests failed ($LASTEXITCODE)" }

Write-Output "[RUN 1] (lives=$Lives)"
& $exe "--lives=$Lives" "--out=$r1"
if ($LASTEXITCODE -ne 0) { throw "Run 1 failed ($LASTEXITCODE)" }

Write-Output "[RUN 2] (lives=$Lives)"
& $exe "--lives=$Lives" "--out=$r2"
if ($LASTEXITCODE -ne 0) { throw "Run 2 failed ($LASTEXITCODE)" }

Write-Output "[PYTHON ORACLE]"
python (Join-Path $SrcRoot 'oracles\verify_ophidian.py')
if ($LASTEXITCODE -ne 0) { throw "Python oracle failed ($LASTEXITCODE)" }
