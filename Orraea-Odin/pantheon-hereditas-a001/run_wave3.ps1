$ErrorActionPreference = "Stop"
$src = "C:\code land\clean-rust\Orraea-Odin\pantheon-hereditas-a001"
$tgt = "C:\orraea-odin-target\pantheon-hereditas-a001"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $tgt, "$tgt\w3_run1", "$tgt\w3_run2" | Out-Null

$odinFiles = Get-ChildItem "$src\shared\*.odin", "$src\wave3_blastema\*.odin", "$src\wave3_nomos\*.odin" -ErrorAction SilentlyContinue
$codeLines = $odinFiles | ForEach-Object { Get-Content $_.FullName } | ForEach-Object { $_ -replace '//.*$', '' } | Where-Object { $_ -notmatch '^\s*import\s' }
$floatHits = ($codeLines | Select-String -Pattern '\bf(16|32|64)\b' | Measure-Object).Count
$doHits    = ($codeLines | Select-String -Pattern '\bdo\b' | Measure-Object).Count
$divHits   = ($codeLines | Select-String -Pattern '[^/]/[^/]' | Measure-Object).Count
$modHits   = ($codeLines | Select-String -Pattern '%' | Measure-Object).Count
Write-Output "WAVE3_STATIC_SCAN: float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) { throw "Static hygiene violation!" }

# Separate isolated builds prevent frozen donor `credit` vs `credit_law` package-name link seam
odin test "$src\wave3_blastema\tests" "-collection:kitsune=$kitsune" -out:"$tgt\w3b_test.exe" -vet -vet-packages:wave3_blastema,her_shared,wave3b_tests -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test wave3_blastema failed" }

odin test "$src\wave3_nomos\tests" "-collection:kitsune=$kitsune" -out:"$tgt\w3n_test.exe" -vet -vet-packages:wave3_nomos,her_shared,wave3n_tests -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test wave3_nomos failed" }

odin build "$src\wave3_blastema\cli" "-collection:kitsune=$kitsune" -out:"$tgt\hereditas_w3_blastema.exe" -o:speed -microarch:native -vet -vet-packages:wave3_blastema,her_shared,main -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build wave3_blastema failed" }

odin build "$src\wave3_nomos\cli" "-collection:kitsune=$kitsune" -out:"$tgt\hereditas_w3_nomos.exe" -o:speed -microarch:native -vet -vet-packages:wave3_nomos,her_shared,main -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build wave3_nomos failed" }

& "$tgt\hereditas_w3_blastema.exe" "$tgt\w3_run1\w3_blastema_results.json"
if ($LASTEXITCODE -ne 0) { throw "blastema run1 failed" }
& "$tgt\hereditas_w3_blastema.exe" "$tgt\w3_run2\w3_blastema_results.json"
if ($LASTEXITCODE -ne 0) { throw "blastema run2 failed" }

& "$tgt\hereditas_w3_nomos.exe" "$tgt\w3_run1\w3_nomos_results.json"
if ($LASTEXITCODE -ne 0) { throw "nomos run1 failed" }
& "$tgt\hereditas_w3_nomos.exe" "$tgt\w3_run2\w3_nomos_results.json"
if ($LASTEXITCODE -ne 0) { throw "nomos run2 failed" }

python "$src\oracles\verify_wave3.py" "$tgt\w3_run1\w3_blastema_results.json" "$tgt\w3_run2\w3_blastema_results.json" "$tgt\w3_run1\w3_nomos_results.json" "$tgt\w3_run2\w3_nomos_results.json"
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
Remove-Item -Force -ErrorAction SilentlyContinue "$tgt\w3b_test.exe", "$tgt\w3n_test.exe"
