$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\pantheon\reactions\alkahest-enzymopoeia-a014"
$tgtDir = "C:\orraea-odin-target\pantheon\runs\alkahest-enzymopoeia-a014"
New-Item -ItemType Directory -Force -Path $tgtDir | Out-Null

Write-Host "=== 1. ENZYMOPOEIA HYGIENE WATCHDOG ==="
$f_hits = 0; $do_hits = 0
$lines = Get-Content "$srcDir\src\main.odin"
for ($i = 0; $i -lt $lines.Count; $i++) {
    $ln = $lines[$i] -replace '//.*$',''
    if ($ln -match '\b(f16|f32|f64|float)\b') { Write-Host "FLOAT HIT:$($i+1): $ln"; $f_hits++ }
    if ($ln -match '\bdo\b') { Write-Host "DO HIT:$($i+1): $ln"; $do_hits++ }
}
Write-Host "HYGIENE: float=$f_hits do=$do_hits"
if ($f_hits -ne 0 -or $do_hits -ne 0) { exit 2 }

Write-Host "=== 2. ODIN BUILD ==="
$exe = "$tgtDir\enzymopoeia_a014.exe"
odin build "$srcDir\src" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:$exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 3. RUN ENZYMOPOEIA-a014 (300M EVENTS, 2B EVALS, 18.75M DECISIONS, 1M TRACES) ==="
& $exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
