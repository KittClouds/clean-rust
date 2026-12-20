$ErrorActionPreference = 'Stop'

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$target = 'C:\orraea-arena-target'
if (-not (Test-Path -LiteralPath $odin)) { throw "Odin compiler not found: $odin" }
New-Item -ItemType Directory -Force -Path $target | Out-Null
Set-Location -LiteralPath $repo

$common = @(
    '-collection:kitsune=Orraea-Odin\kitsune-fst\src',
    '-collection:kitsune_origin_slp=Orraea-Odin\kitsune-origin-slp\src',
    '-extra-linker-flags:/LIBPATH:C:\orraea-odin-target',
    '-o:speed', '-microarch:native', '-vet', '-vet-packages:orraea_arena'
)

& $odin build 'Orraea-Odin\orraea-arena\cli' @common '-out:C:\orraea-arena-target\orraea-arena.exe'
if ($LASTEXITCODE -ne 0) { throw "Arena CLI build failed with exit code $LASTEXITCODE" }

& $odin test 'Orraea-Odin\orraea-arena\src' @common '-define:ODIN_TEST_THREADS=1' '-out:C:\orraea-arena-target\arena-test.exe'
if ($LASTEXITCODE -ne 0) { throw "Arena tests failed with exit code $LASTEXITCODE" }

& 'C:\orraea-arena-target\orraea-arena.exe' all --no-gpu
if ($LASTEXITCODE -ne 0) { throw "Integrated Arena run failed with exit code $LASTEXITCODE" }

Write-Host 'Arena build, tests, and headless in-process tour run completed.'
