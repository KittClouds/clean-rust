$ErrorActionPreference = "Stop"
$src = "C:\code land\clean-rust\Orraea-Odin\metachimera-a001"
$tgt = "C:\orraea-odin-target\metachimera-a001"
New-Item -ItemType Directory -Force -Path $tgt, "$tgt\run1", "$tgt\run2" | Out-Null

# 1. Static hygiene scan across metachimera-a001/src and cli
$srcFiles  = Get-ChildItem "$src\src\*.odin" -ErrorAction SilentlyContinue
$allFiles  = Get-ChildItem "$src\src\*.odin", "$src\cli\*.odin" -ErrorAction SilentlyContinue
$allLines  = $allFiles | ForEach-Object { Get-Content $_.FullName } | ForEach-Object { $_ -replace '//.*$', '' } | Where-Object { $_ -notmatch '^\s*import\s' }
$srcLines  = $srcFiles | ForEach-Object { Get-Content $_.FullName } | ForEach-Object { $_ -replace '//.*$', '' } | Where-Object { $_ -notmatch '^\s*import\s' }
$floatHits = ($allLines | Select-String -Pattern '\bf(16|32|64)\b' | Measure-Object).Count
$doHits    = ($allLines | Select-String -Pattern '\bdo\b' | Measure-Object).Count
$divHits   = ($srcLines | Select-String -Pattern '[^/]/[^/]' | Measure-Object).Count
$modHits   = ($srcLines | Select-String -Pattern '%' | Measure-Object).Count
Write-Output "METACHIMERA_STATIC_SCAN: float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) {
    throw "Static hygiene violation!"
}

# 2. Unit test with tracking allocator (checks 0 leaks)
odin test "$src\src" -out:"$tgt\mc_test.exe" -vet -vet-packages:metachimera_a001 -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test metachimera_a001 failed" }

# 3. Build standalone organism binary
odin build "$src\cli" -out:"$tgt\metachimera_a001.exe" -o:speed -microarch:native -vet -vet-packages:metachimera_a001,main -strict-style -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build metachimera_a001 failed" }

# 4. Dual-pass execution
& "$tgt\metachimera_a001.exe" "$tgt\run1\report.json"
if ($LASTEXITCODE -ne 0) { throw "run1 failed" }
& "$tgt\metachimera_a001.exe" "$tgt\run2\report.json"
if ($LASTEXITCODE -ne 0) { throw "run2 failed" }

# 5. Python 3 independent oracle verification
if (Test-Path "$src\py_oracle\verify_metachimera_a001.py") {
    python "$src\py_oracle\verify_metachimera_a001.py" "$tgt\run1\report.json" "$tgt\run2\report.json"
    if ($LASTEXITCODE -ne 0) { throw "oracle verification failed" }
}
Remove-Item -Force -ErrorAction SilentlyContinue "$tgt\mc_test.exe"
