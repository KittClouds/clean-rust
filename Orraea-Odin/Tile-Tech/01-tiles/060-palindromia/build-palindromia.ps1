# Builds and checks PALINDROMIA-a001: gates PAL-G0 to PAL-G5. Stops with a nonzero code at the first failure.
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\palindromia"
$exe = "$out\palindromia_a001.exe"
$flags = "-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Stop-If([bool]$bad, [string]$why) { if ($bad) { Write-Host "FAILED: $why"; exit 1 } }
function Get-Cpu { [math]::Round((Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples 2 | ForEach-Object { $_.CounterSamples[0].CookedValue } | Measure-Object -Average).Average, 1) }

Write-Host "=== 1. HYGIENE OF src ==="
$count = [ordered]@{ float_hits = 0; do_hits = 0; core_divmod = 0; other_imports = 0; heap_calls = 0 }
$rule = @{ float_hits = '\b(f16|f32|f64|float)\b'; do_hits = '\bdo\b'; core_divmod = '[/%]'; other_imports = '^\s*(foreign\s+)?import\b(?!\s+"core:math/bits")'; heap_calls = '\b(new|make|append|new_clone|free|delete)\s*\(' }
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin") {
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        $code = $line -replace '//.*$', ''
        foreach ($k in $rule.Keys) {
            $test = if ($k -eq "core_divmod") { $code -replace '"core:math/bits"', '' } else { $code }
            if ($test -match $rule[$k]) { Write-Host "$k $($f.Name):${n}: $line"; $count[$k]++ }
        }
    }
}
Write-Host (($count.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join " ")
Stop-If (($count.Values | Measure-Object -Sum).Sum -ne 0) "src hygiene"

Write-Host "=== 2. TESTS AND BUILD ==="
odin test "$pkg\tests" $flags "-out:$out\pal_test.exe"
Stop-If ($LASTEXITCODE -ne 0) "tests"
odin build "$pkg\cli" $flags "-out:$exe"
Stop-If ($LASTEXITCODE -ne 0) "build"

Write-Host "=== 3. TIMING ==="
# Repeat only while the machine is busy; the times themselves never decide it. The last attempt is the one kept.
for ($attempt = 1; $attempt -le 6; $attempt++) {
    $before = Get-Cpu
    for ($wait = 0; $before -gt 15 -and $wait -lt 5; $wait++) { $before = Get-Cpu }
    $lines = & $exe --timing --out-dir $out
    Stop-If ($LASTEXITCODE -ne 0) "timing"
    $after = Get-Cpu
    $quiet = if ([math]::Max($before, $after) -le 15) { "QUIET_HOST" } else { "BUSY_HOST" }
    Write-Host "attempt $attempt $quiet cpu_before=$before% cpu_after=$after%"
    if ($quiet -eq "QUIET_HOST") { break }
}
$attempt = [math]::Min($attempt, 6)
$lines | Write-Host

Write-Host "=== 4. EXPERIMENTS, TWICE ==="
foreach ($r in "run1", "run2") {
    & $exe --out-dir "$out\$r"
    Stop-If ($LASTEXITCODE -ne 0) "experiments in $r"
}

Write-Host "=== 5. STORE DAMAGE AND PYTHON VERIFIER ==="
$oracle = Start-Process python -ArgumentList "-I", "-B", "`"$pkg\oracles\verify_pal.py`"", "$out\run1", "$out\run2" -NoNewWindow -PassThru -RedirectStandardOutput "$out\oracle.txt"
$null = $oracle.Handle # keeps the exit code readable
& $exe --verify "$out\run1\pal_store.bin"
Stop-If ($LASTEXITCODE -ne 0) "an intact store was refused"
& $exe --byte-flip --out-dir $out
Stop-If ($LASTEXITCODE -ne 4) "a damaged store did not exit 4"
$sweep = & $exe --tamper-sweep
Write-Host $sweep
Stop-If ($LASTEXITCODE -ne 0) "tamper sweep"
$oracle.WaitForExit()
$oracleText = [IO.File]::ReadAllLines("$out\oracle.txt")
$oracleText | Write-Host
Stop-If ($oracle.ExitCode -ne 0) "python verifier"

Write-Host "=== 6. DOCUMENTS, RECEIPT, MANIFEST ==="
foreach ($f in "RESULTS.md", "NEGATIVE-RESULTS.md", "PAL-A001-SUMMARY.json") { Copy-Item -LiteralPath "$out\run1\$f" -Destination "$pkg\$f" -Force }
$utf8 = New-Object Text.UTF8Encoding $false
$t = [IO.File]::ReadAllText("$out\pal_timing.json") | ConvertFrom-Json
$timing = [ordered]@{ host = $quiet; attempts = $attempt; cpu_before_percent = $before; cpu_after_percent = $after; unit = "picoseconds per call" }
foreach ($p in $t.PSObject.Properties) { if ($p.Name -notin "unit", "sink") { $timing[$p.Name] = [ordered]@{ p50 = $p.Value.p50_ps; p95 = $p.Value.p95_ps } } }
$receipt = [ordered]@{
    package = "palindromia-a001"; authority = "proposed"; decision = "HOLD"; review = "ai_only_self_audit"
    gates = [ordered]@{ "PAL-G0" = "PASS"; "PAL-G1" = "PASS"; "PAL-G2" = "PASS"; "PAL-G3" = "PASS"; "PAL-G4" = "PASS"; "PAL-G5" = "PASS" }
    hygiene = $count
    run_outputs = [ordered]@{}
    python_verifier = $oracleText[-1]; store_sweep = "$sweep"
    timing = $timing
}
foreach ($f in Get-ChildItem -File "$out\run1") { $receipt.run_outputs[$f.Name] = Get-Sha $f.FullName }
$mutants = "$out\mutants\MUTANTS.json"
$newest = Get-ChildItem -File -Recurse "$pkg\src", "$pkg\tests", "$pkg\cli", "$pkg\oracles" | Sort-Object LastWriteTime | Select-Object -Last 1
# Leave out breakage results that are older than the code they describe.
if ((Test-Path -LiteralPath $mutants) -and (Get-Item -LiteralPath $mutants).LastWriteTime -gt $newest.LastWriteTime) {
    $m = [IO.File]::ReadAllText($mutants) | ConvertFrom-Json
    $receipt["deliberate_breakages"] = [ordered]@{ tried = $m.breakages; caught = $m.caught; control_clean = $m.control_clean }
}
[IO.File]::WriteAllText("$pkg\PAL-A001-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 5) -replace "`r`n", "`n") + "`n", $utf8)
$manifest = "$pkg\PAL-A001-MANIFEST.sha256"
$lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.FullName -ne $manifest } |
    ForEach-Object { "$(Get-Sha $_.FullName) *$($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
[IO.File]::WriteAllText($manifest, ($lines -join "`n") + "`n", $utf8)
Write-Host "MANIFEST_FILES=$($lines.Count)"
Write-Host "PALINDROMIA_A001_BUILD_AND_VERIFY_COMPLETE=true"
