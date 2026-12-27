$ErrorActionPreference = "Stop"
$src = "C:\code land\clean-rust\Orraea-Odin\pantheon-hereditas-a001"
$tgt = "C:\orraea-odin-target\pantheon-hereditas-a001"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $tgt, "$tgt\w2_run1", "$tgt\w2_run2" | Out-Null

$odinFiles = Get-ChildItem "$src\shared\*.odin", "$src\wave2_anatomy\*.odin" -ErrorAction SilentlyContinue
$codeLines = $odinFiles | ForEach-Object { Get-Content $_.FullName } | ForEach-Object { $_ -replace '//.*$', '' } | Where-Object { $_ -notmatch '^\s*import\s' }
$floatHits = ($codeLines | Select-String -Pattern '\bf(16|32|64)\b' | Measure-Object).Count
$doHits    = ($codeLines | Select-String -Pattern '\bdo\b' | Measure-Object).Count
$divHits   = ($codeLines | Select-String -Pattern '[^/]/[^/]' | Measure-Object).Count
$modHits   = ($codeLines | Select-String -Pattern '%' | Measure-Object).Count
Write-Output "WAVE2_STATIC_SCAN: float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) { throw "Static hygiene violation!" }

odin test "$src\wave2_anatomy\tests" "-collection:kitsune=$kitsune" -out:"$tgt\w2_test.exe" -vet -vet-packages:wave2_anatomy,her_shared,wave2_tests -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test failed" }

odin build "$src\wave2_anatomy\cli" "-collection:kitsune=$kitsune" -out:"$tgt\hereditas_w2.exe" -o:speed -microarch:native -vet -vet-packages:wave2_anatomy,her_shared,main -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

& "$tgt\hereditas_w2.exe" "$tgt\w2_run1\w2_results.json"
if ($LASTEXITCODE -ne 0) { throw "run1 failed" }
& "$tgt\hereditas_w2.exe" "$tgt\w2_run2\w2_results.json"
if ($LASTEXITCODE -ne 0) { throw "run2 failed" }

python "$src\oracles\verify_wave2.py" "$tgt\w2_run1\w2_results.json" "$tgt\w2_run2\w2_results.json"
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
Remove-Item -Force -ErrorAction SilentlyContinue "$tgt\w2_test.exe"
