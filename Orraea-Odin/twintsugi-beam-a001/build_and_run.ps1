$ErrorActionPreference = "Stop"
$odin    = "C:\Tools\Odin\dev-2026-12\odin.exe"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
$base    = "C:\code land\clean-rust\Orraea-Odin\twintsugi-beam-a001"
$tgt     = "C:\orraea-odin-target\twintsugi-beam-a001"
New-Item -ItemType Directory -Force -Path "$tgt\run1","$tgt\run2","$base\oracles" | Out-Null

# Static hygiene scan on src/*.odin (strip comments & string literals)
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
foreach ($f in Get-ChildItem "$base\src\*.odin") {
    $txt = Get-Content $f.FullName -Raw
    $clean = [regex]::Replace($txt, '//[^\r\n]*', '')
    $clean = [regex]::Replace($clean, '"(?:\\.|[^"\\])*"', '""')
    $floatHits += ([regex]::Matches($clean, '\b(f16|f32|f64|float)\b')).Count
    $doHits    += ([regex]::Matches($clean, '\bdo\b')).Count
    $divHits   += ([regex]::Matches($clean, '/')).Count
    $modHits   += ([regex]::Matches($clean, '%')).Count
}
Write-Host "STATIC_SCAN: float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if (($floatHits + $doHits + $divHits + $modHits) -ne 0) { throw "STATIC HYGIENE FAILED!" }

& $odin test "$base\tests" "-collection:kitsune=$kitsune" -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:"$tgt\tt1_tests.exe"
if ($LASTEXITCODE -ne 0) { throw "odin test FAILED!" }

$exe = "$tgt\twintsugi_beam_a001.exe"
& $odin build "$base\cli" "-collection:kitsune=$kitsune" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:$exe
if ($LASTEXITCODE -ne 0) { throw "odin build FAILED!" }
Write-Host "BUILT: $exe ($((Get-Item $exe).Length) B)"

& $exe "--out=$tgt\run1\tt1_a001_results.json"
if ($LASTEXITCODE -ne 0) { throw "run1 FAILED!" }
& $exe "--out=$tgt\run2\tt1_a001_results.json" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "run2 FAILED!" }

python "$base\oracles\verify_tt1.py"
if ($LASTEXITCODE -ne 0) { throw "oracle FAILED!" }
