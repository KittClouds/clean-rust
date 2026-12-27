$ErrorActionPreference = "Stop"
$src = "C:\code land\clean-rust\Orraea-Odin\episteme-a003"
$tgt = "C:\orraea-odin-target\episteme-a003"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
$wbCbwa = "C:\code land\clean-rust\Orraea-Odin\orraea-eyes\wave2_bedrock\cbwa-v2\src"
$mn     = "C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\src"
$ds     = "C:\code land\clean-rust\Orraea-Odin\dragonfly-spanner\src"
$kt     = "C:\code land\clean-rust\Orraea-Odin\kitsune-trace\src"
New-Item -ItemType Directory -Force -Path $tgt, "$tgt\run1", "$tgt\run2" | Out-Null

# 1. Static hygiene scan across episteme-a003/src and cli
$srcFiles  = Get-ChildItem "$src\src\*.odin" -ErrorAction SilentlyContinue
$allFiles  = Get-ChildItem "$src\src\*.odin", "$src\cli\*.odin" -ErrorAction SilentlyContinue
$allLines  = $allFiles | ForEach-Object { Get-Content $_.FullName } | ForEach-Object { $_ -replace '//.*$', '' } | Where-Object { $_ -notmatch '^\s*import\s' }
$srcLines  = $srcFiles | ForEach-Object { Get-Content $_.FullName } | ForEach-Object { $_ -replace '//.*$', '' } | Where-Object { $_ -notmatch '^\s*import\s' }
$floatHits = ($allLines | Select-String -Pattern '\bf(16|32|64)\b' | Measure-Object).Count
$doHits    = ($allLines | Select-String -Pattern '\bdo\b' | Measure-Object).Count
$divHits   = ($srcLines | Select-String -Pattern '[^/]/[^/]' | Measure-Object).Count
$modHits   = ($srcLines | Select-String -Pattern '%' | Measure-Object).Count
Write-Output "EPISTEME_STATIC_SCAN: float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) { throw "Static hygiene violation!" }

# 2. Unit test with tracking allocator
odin test "$src\src" "-collection:kitsune=$kitsune" -out:"$tgt\epi_test.exe" -vet -vet-packages:episteme_a003 -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test episteme failed" }

# 3. Build main organism binary + companion eye binary (separating wave2_bedrock cbwa_v2 cleanly)
odin build "$src\cli" "-collection:kitsune=$kitsune" -out:"$tgt\episteme_a003.exe" -o:speed -microarch:native -vet -vet-packages:episteme_a003,main -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build episteme_a003 failed" }

odin build "$src\eye_cli" "-collection:kitsune=$kitsune" "-collection:cbwa=$wbCbwa" "-collection:mn=$mn" "-collection:ds=$ds" "-collection:kt=$kt" -out:"$tgt\epi_eye_a003.exe" -o:speed -microarch:native -vet -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build epi_eye_a003 failed" }

# 4. Dual-pass execution of both binaries + Python 3 oracle
& "$tgt\episteme_a003.exe" "$tgt\run1\report.json" "$tgt\run1\handoff.txt"
if ($LASTEXITCODE -ne 0) { throw "run1 failed" }
& "$tgt\epi_eye_a003.exe" "$tgt\run1\handoff.txt" "$tgt\run1\eye.json"
if ($LASTEXITCODE -ne 0) { throw "eye run1 failed" }

& "$tgt\episteme_a003.exe" "$tgt\run2\report.json" "$tgt\run2\handoff.txt"
if ($LASTEXITCODE -ne 0) { throw "run2 failed" }
& "$tgt\epi_eye_a003.exe" "$tgt\run2\handoff.txt" "$tgt\run2\eye.json"
if ($LASTEXITCODE -ne 0) { throw "eye run2 failed" }

python "$src\py_oracle\verify_episteme.py" "$tgt\run1\report.json" "$tgt\run2\report.json" "$tgt\run1\eye.json" "$tgt\run2\eye.json"
if ($LASTEXITCODE -ne 0) { throw "oracle failed" }
Remove-Item -Force -ErrorAction SilentlyContinue "$tgt\epi_test.exe"
