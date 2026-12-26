$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\physis-a003"
$outDir = "C:\orraea-odin-target\physis-a003"
$exe    = Join-Path $outDir "physis_a003.exe"
$json   = Join-Path $outDir "physis_a003_results.json"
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

Write-Host "[2/4] Building standalone physis-a003 (ANISOTROPIA) native Odin runner..."
$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors")
& $Odin build (Join-Path $srcDir "cli") -out:$exe @flags "-vet-packages:main,physis_a003"
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

Write-Host "[3/4] Running PHYSIS-A003 (Fano Monotonicity + G4b SYM/ASYM_H/ASYM_V/Decay)..."
& $exe $json | Out-Host
if ($LASTEXITCODE -ne 0) { throw "run failed" }

Write-Host "[4/4] Clean-room Python 3 oracle..."
& python (Join-Path $srcDir "oracles\verify_ph3.py") $json
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
