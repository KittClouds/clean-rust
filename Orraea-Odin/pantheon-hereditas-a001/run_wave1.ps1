$ErrorActionPreference = "Stop"
$src = "C:\code land\clean-rust\Orraea-Odin\pantheon-hereditas-a001"
$tgt = "C:\orraea-odin-target\pantheon-hereditas-a001"
New-Item -ItemType Directory -Force -Path $tgt | Out-Null
New-Item -ItemType Directory -Force -Path "$tgt\w1_run1" | Out-Null
New-Item -ItemType Directory -Force -Path "$tgt\w1_run2" | Out-Null

# 1. Static hygiene scan across shared and wave1_hereditas (strip comments & imports cleanly)
$odinFiles = Get-ChildItem "$src\shared\*.odin", "$src\wave1_hereditas\*.odin" -ErrorAction SilentlyContinue
$codeLines = $odinFiles | ForEach-Object { Get-Content $_.FullName } | ForEach-Object { $_ -replace '//.*$', '' } | Where-Object { $_ -notmatch '^\s*import\s' }
$floatHits = ($codeLines | Select-String -Pattern '\bf(16|32|64)\b' | Measure-Object).Count
$doHits    = ($codeLines | Select-String -Pattern '\bdo\b' | Measure-Object).Count
$divHits   = ($codeLines | Select-String -Pattern '[^/]/[^/]' | Measure-Object).Count
$modHits   = ($codeLines | Select-String -Pattern '%' | Measure-Object).Count
Write-Output "WAVE1_STATIC_SCAN: float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) { throw "Static hygiene violation!" }

$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"

# 2. Unit tests with tracking allocator
odin test "$src\wave1_hereditas\tests" "-collection:kitsune=$kitsune" -out:"$tgt\w1_test.exe" -vet -vet-packages:wave1_hereditas,her_shared,wave1_tests -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test failed" }

# 3. Release build + dual-pass determinism
odin build "$src\wave1_hereditas\cli" "-collection:kitsune=$kitsune" -out:"$tgt\hereditas_w1.exe" -o:speed -microarch:native -vet -vet-packages:wave1_hereditas,her_shared,main -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

& "$tgt\hereditas_w1.exe" "$tgt\w1_run1\w1_results.json"
if ($LASTEXITCODE -ne 0) { throw "run1 failed" }
& "$tgt\hereditas_w1.exe" "$tgt\w1_run2\w1_results.json"
if ($LASTEXITCODE -ne 0) { throw "run2 failed" }

# 4. Python 3 oracle
python "$src\oracles\verify_wave1.py" "$tgt\w1_run1\w1_results.json" "$tgt\w1_run2\w1_results.json"
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
Remove-Item -Force -ErrorAction SilentlyContinue "$tgt\w1_test.exe"
