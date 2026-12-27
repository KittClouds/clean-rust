$ErrorActionPreference = "Stop"

$Odin   = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Root   = "C:\code land\clean-rust\Orraea-Odin\stem-cell-a004"
$Target = "C:\orraea-odin-target\stem-cell-a004"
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

# 2. Strict Odin Test (-o:speed, zero memory leaks)
& $Odin test "$Root\tests" -out:"$Target\sc4_test.exe" -o:speed -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test failed!" }

# 3. Strict Release Build
& $Odin build "$Root\cli" -out:"$Target\stem_cell_a004.exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build failed!" }

# 4. Dual-Pass Determinism Runs
& "$Target\stem_cell_a004.exe" "$Target\run1"
if ($LASTEXITCODE -ne 0) { throw "run1 failed!" }
& "$Target\stem_cell_a004.exe" "$Target\run2"
if ($LASTEXITCODE -ne 0) { throw "run2 failed!" }

# 5. Independent Python 3 Oracle Verification
python "$Root\oracles\verify_sc4.py" "$Target\run1\sc4_a004_results.json" "$Target\run2\sc4_a004_results.json" "$Root\oracles\ORACLE-VERIFY.json"
if ($LASTEXITCODE -ne 0) { throw "verify_sc4.py failed!" }
