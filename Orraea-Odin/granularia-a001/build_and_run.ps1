$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\granularia-a001"
$outDir = "C:\orraea-odin-target\granularia-a001"
$exe    = Join-Path $outDir "granularia_a001.exe"
$json   = Join-Path $outDir "granularia_a001_results.json"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

Write-Host "[1/4] Static integer-hygiene scan on src/*.odin..."
$srcFiles  = Get-ChildItem (Join-Path $srcDir "src\*.odin")
$codeLines = $srcFiles | ForEach-Object { Get-Content $_.FullName } | ForEach-Object { $_ -replace '//.*$', '' }
$floatHits = ($codeLines | Select-String -Pattern '\bf32\b|\bf64\b' | Measure-Object).Count
$doHits    = ($codeLines | Select-String -Pattern '\bdo\b' | Measure-Object).Count
$divHits   = ($codeLines | Select-String -Pattern '[^/]/[^/*]' | Measure-Object).Count
$modHits   = ($codeLines | Select-String -Pattern '%' | Measure-Object).Count
Write-Host "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -gt 0 -or $doHits -gt 0 -or $divHits -gt 0 -or $modHits -gt 0) { throw "Static hygiene failed!" }

Write-Host "[2/4] Building standalone granulatia-a001 native Odin runner..."
$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors")
& $Odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main,granulatia_a001"
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

Write-Host "[3/4] Running GRANULARIA-A001 (G0 Resolution Sweep + G1 Robust XOR + G2 16/16 Acquisition)..."
& $exe $json | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run failed" }

Write-Host "[4/4] Independent scalar & exact-rational Python 3 oracle..."
& python (Join-Path $srcDir "oracles\verify_gr1.py") $json
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
