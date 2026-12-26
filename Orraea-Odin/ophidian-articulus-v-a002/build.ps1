param(
    [int]$R1Lives = 512,
    [int]$N1Lives = 128,
    [switch]$WithH8R
)
$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\ophidian-articulus-v-a002"
$tgtDir = "C:\orraea-odin-target\ophidian-articulus-v-a002"
$odin   = "C:\Tools\Odin\dev-2026-12\odin.exe"
$exe    = Join-Path $tgtDir "ophidian_articulus_v_a002.exe"

# 1. Static hygiene check inside src/*.odin (zero float, zero `do`, zero `/` or `%`)
$files = Get-ChildItem "$srcDir\src\*.odin"
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
foreach ($f in $files) {
    $lines = Get-Content $f.FullName
    foreach ($ln in $lines) {
        $code = (($ln -split "//", 2)[0]) -replace '"[^"]*"', '""'
        if ($code -match '\b(f32|f64|f16)\b') { $floatHits++ }
        if ($code -match '\bdo\b') { $doHits++ }
        if ($code -match '(?<![/*])/(?![/*=])') { $divHits++ }
        if ($code -match '%') { $modHits++ }
    }
}
Write-Output "HYGIENE: float_hits=$floatHits do_hits=$doHits div_hits=$divHits mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) {
    throw "Static hygiene check FAILED!"
}

# 2. Odin unit tests
& $odin test "$srcDir\tests" -collection:kitsune="C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src" -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin test FAILED!" }

# 3. Release build
& $odin build "$srcDir\cli" -out:$exe -collection:kitsune="C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
if ($LASTEXITCODE -ne 0) { throw "odin build FAILED!" }
Write-Output "BUILT: $exe ($((Get-Item $exe).Length) B)"

# 4. Run 1 & Run 2 determinism check
$extra = @()
if ($WithH8R) { $extra += "--with-h8r" }
& $exe "--out=$tgtDir\run1" "--r1-lives=$R1Lives" "--n1-lives=$N1Lives" @extra
if ($LASTEXITCODE -ne 0) { throw "run1 FAILED!" }
& $exe "--out=$tgtDir\run2" "--r1-lives=$R1Lives" "--n1-lives=$N1Lives" @extra | Select-Object -Last 3
if ($LASTEXITCODE -ne 0) { throw "run2 FAILED!" }

# 5. Python independent oracle
python "$srcDir\oracles\verify_ophidian_a002.py"
if ($LASTEXITCODE -ne 0) { throw "Python oracle FAILED!" }
