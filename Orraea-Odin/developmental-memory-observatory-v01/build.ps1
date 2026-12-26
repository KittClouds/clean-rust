$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\developmental-memory-observatory-v01"
$tgtDir = "C:\orraea-odin-target\developmental-memory-observatory-v01"
$odin   = "C:\Tools\Odin\dev-2026-12\odin.exe"
$exe    = Join-Path $tgtDir "dmo_00a.exe"

# 1. Static hygiene check inside src/*.odin (zero float, zero `do`, zero `/` or `%`)
$files = Get-ChildItem "$srcDir\src\*.odin"
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
foreach ($f in $files) {
    foreach ($ln in Get-Content $f.FullName) {
        $code = (($ln -split "//", 2)[0]) -replace '"[^"]*"', '""'
        if ($code -match '\b(f32|f64|f16)\b') { $floatHits++ }
        if ($code -match '\bdo\b') { $doHits++ }
        if ($code -match '(?<![/*])/(?![/*=])') { $divHits++ }
        if ($code -match '%') { $modHits++ }
    }
}
Write-Output "HYGIENE: float_hits=$floatHits do_hits=$doHits div_hits=$divHits mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) { throw "Hygiene FAILED!" }

# 2. Odin tests
& $odin test "$srcDir\tests" -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test FAILED!" }

# 3. Release build
& $odin build "$srcDir\cli" -out:$exe -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build FAILED!" }
Write-Output "BUILT: $exe ($((Get-Item $exe).Length) B)"

# 4. Run 1 & Run 2 determinism
& $exe "--out=$tgtDir\run1"
if ($LASTEXITCODE -ne 0) { throw "run1 FAILED!" }
& $exe "--out=$tgtDir\run2" | Select-Object -Last 2
if ($LASTEXITCODE -ne 0) { throw "run2 FAILED!" }

# 5. Python exact-rational oracle
python "$srcDir\oracle\verify_dmo.py"
if ($LASTEXITCODE -ne 0) { throw "Python oracle FAILED!" }
