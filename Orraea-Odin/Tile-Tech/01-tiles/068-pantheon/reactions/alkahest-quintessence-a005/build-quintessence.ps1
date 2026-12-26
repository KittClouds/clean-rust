$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\pantheon\reactions\alkahest-quintessence-a005"
$tgtDir = "C:\orraea-odin-target\pantheon\runs\alkahest-quintessence-a005"
New-Item -ItemType Directory -Force -Path $tgtDir | Out-Null

Write-Host "=== 1. QUINTESSENCE HYGIENE WATCHDOG ==="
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
$exe = "$tgtDir\quintessence_a005.exe"
odin build "$srcDir\src" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:$exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 3. RUN 10,240 RECOVERY FIXTURES + 10.48M EVALS ==="
& $exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Get-Content "$tgtDir\CATALYTIC-PARETO.csv"
