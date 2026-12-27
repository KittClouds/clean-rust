$ErrorActionPreference = "Stop"

$Odin   = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Root   = "C:\code land\clean-rust\Orraea-Odin\pantheon-frontier-ascension-a001"
$Target = "C:\orraea-odin-target\pantheon-frontier-ascension-a001"
New-Item -ItemType Directory -Force -Path $Target, "$Target\w2_run1", "$Target\w2_run2" | Out-Null

# 1. Static Hygiene Scan across wave2/*.odin (zero floats, zero `do`, zero `/` or `%`)
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
foreach ($f in Get-ChildItem "$Root\wave2\*.odin") {
    $txt = Get-Content $f.FullName -Raw
    $clean = [regex]::Replace($txt, '//[^\r\n]*', '')
    $clean = [regex]::Replace($clean, '"(?:\\.|[^"\\])*"', '""')
    $floatHits += ([regex]::Matches($clean, '\b(f16|f32|f64|float)\b')).Count
    $doHits    += ([regex]::Matches($clean, '\bdo\b')).Count
    $divHits   += ([regex]::Matches($clean, '/')).Count
    $modHits   += ([regex]::Matches($clean, '%')).Count
}
Write-Output "WAVE2_STATIC_SCAN: float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if (($floatHits + $doHits + $divHits + $modHits) -ne 0) {
    throw "Wave 2 static hygiene check failed!"
}

# 2. Strict Odin Test (-o:speed, zero leaks)
& $Odin test "$Root\wave2\tests" -out:"$Target\w2_test.exe" -o:speed -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "Wave 2 odin test failed!" }

# 3. Release Build
& $Odin build "$Root\wave2\cli" -out:"$Target\frontier_w2.exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "Wave 2 odin build failed!" }

# 4. Dual-Pass Determinism Runs
& "$Target\frontier_w2.exe" "$Target\w2_run1"
if ($LASTEXITCODE -ne 0) { throw "Wave 2 run1 failed!" }
& "$Target\frontier_w2.exe" "$Target\w2_run2"
if ($LASTEXITCODE -ne 0) { throw "Wave 2 run2 failed!" }

# 5. Python 3 Differential Oracle
python "$Root\oracles\verify_wave2.py" "$Target\w2_run1\w2_results.json" "$Target\w2_run2\w2_results.json" "$Root\oracles\ORACLE-WAVE2.json"
if ($LASTEXITCODE -ne 0) { throw "verify_wave2.py failed!" }
