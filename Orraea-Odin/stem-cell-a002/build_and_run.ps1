$ErrorActionPreference = "Stop"

$Odin    = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
$Root    = "C:\code land\clean-rust\Orraea-Odin\stem-cell-a002"
$Target  = "C:\orraea-odin-target\stem-cell-a002"
New-Item -ItemType Directory -Force -Path $Target, "$Target\run1", "$Target\run2", "$Root\oracles" | Out-Null

# 1. Static Hygiene Scan (zero floats, zero `do`, zero `/` or `%`, zero TwinTsugi imports in src/)
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0; $twinHits = 0
foreach ($f in Get-ChildItem "$Root\src\*.odin") {
    $txt = Get-Content $f.FullName -Raw
    $clean = [regex]::Replace($txt, '//[^\r\n]*', '')
    $clean = [regex]::Replace($clean, '"(?:\\.|[^"\\])*"', '""')
    $floatHits += ([regex]::Matches($clean, '\b(f16|f32|f64|float)\b')).Count
    $doHits    += ([regex]::Matches($clean, '\bdo\b')).Count
    $divHits   += ([regex]::Matches($clean, '/')).Count
    $modHits   += ([regex]::Matches($clean, '%')).Count
    $twinHits  += ([regex]::Matches($clean, 'twintsugi|tt1_')).Count
}
Write-Output "STATIC_SCAN: float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits twintsugi_hits=$twinHits"
if (($floatHits + $doHits + $divHits + $modHits + $twinHits) -ne 0) {
    throw "Static hygiene check failed!"
}

# 2. Strict Odin Test (zero memory leaks)
& $Odin test "$Root\tests" "-collection:kitsune=$Kitsune" -out:"$Target\sc2_test.exe" -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test failed!" }

# 3. Strict Release Build
& $Odin build "$Root\cli" "-collection:kitsune=$Kitsune" -out:"$Target\stem_cell_a002.exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build failed!" }

# 4. Dual-Pass Determinism Runs
& "$Target\stem_cell_a002.exe" "$Target\run1"
if ($LASTEXITCODE -ne 0) { throw "run1 failed!" }
& "$Target\stem_cell_a002.exe" "$Target\run2"
if ($LASTEXITCODE -ne 0) { throw "run2 failed!" }

# 5. Independent Python 3 Oracle Verification (including exact fractions.Fraction M0 proof!)
python "$Root\oracles\verify_sc2.py" "$Target\run1\sc2_a002_results.json" "$Target\run2\sc2_a002_results.json" "$Root\oracles\ORACLE-VERIFY.json"
if ($LASTEXITCODE -ne 0) { throw "verify_sc2.py failed!" }
