$ErrorActionPreference = "Stop"

$Odin    = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
$Root = "C:\code land\clean-rust\Orraea-Odin\stem-cell-a001"
$Target = "C:\orraea-odin-target\stem-cell-a001"
New-Item -ItemType Directory -Force -Path $Target, "$Target\run1", "$Target\run2" | Out-Null

# 1. Static Hygiene Scan (zero floats, zero `do`, zero `/` or `%`, zero TwinTsugi imports in src/)
$srcFiles = Get-ChildItem "$Root\src\*.odin"
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0; $twinHits = 0
foreach ($f in $srcFiles) {
    $lines = Get-Content $f.FullName
    foreach ($ln in $lines) {
        $code = ($ln -split '//')[0] -replace '"[^"]*"', '""'
        if ($code -match '\bf32\b|\bf64\b|\bf16\b') { $floatHits += 1 }
        if ($code -match '\bdo\b') { $doHits += 1 }
        if ($code -match '(?<!/)/(?!=|/)') { $divHits += 1 }
        if ($code -match '%') { $modHits += 1 }
        if ($code -match 'twintsugi|tt1_') { $twinHits += 1 }
    }
}
Write-Output "STATIC_SCAN: float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits twintsugi_hits=$twinHits"
if ($floatHits -gt 0 -or $doHits -gt 0 -or $divHits -gt 0 -or $modHits -gt 0 -or $twinHits -gt 0) {
    throw "Static hygiene check failed!"
}

# 2. Strict Odin Test (zero memory leaks)
& $Odin test "$Root\tests" "-collection:kitsune=$Kitsune" -out:"$Target\sc_test.exe" -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test failed!" }

# 3. Strict Release Build
& $Odin build "$Root\cli" "-collection:kitsune=$Kitsune" -out:"$Target\stem_cell_a001.exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build failed!" }

# 4. Dual-Pass Determinism Runs
& "$Target\stem_cell_a001.exe" "$Target\run1"
if ($LASTEXITCODE -ne 0) { throw "run1 failed!" }
& "$Target\stem_cell_a001.exe" "$Target\run2"
if ($LASTEXITCODE -ne 0) { throw "run2 failed!" }

# 5. Independent Python 3 Oracle Verification
python "$Root\oracles\verify_sc.py" "$Target\run1\sc_a001_results.json" "$Target\run2\sc_a001_results.json" "$Root\oracles\ORACLE-VERIFY.json"
if ($LASTEXITCODE -ne 0) { throw "verify_sc.py failed!" }
