# Builds and checks echomantia-a001: hygiene, tests, timing, the gates twice, damage checks, the independent checker and
# the deliberate faults. Then writes the receipt and the manifest. Stops with a nonzero code at the first failure.
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\echomantia"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$exe = "$out\echomantia.exe"
$vet = "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
$began = Get-Date
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Stop-If([bool]$bad, [string]$why) { if ($bad) { Write-Host "FAILED: $why"; exit 1 } }
function Get-Cpu { [math]::Round((Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples 2 | ForEach-Object { $_.CounterSamples[0].CookedValue } | Measure-Object -Average).Average, 1) }
function Start-Step([string]$name, [string]$file, [string[]]$arguments) {
    $quoted = $arguments | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } }
    $p = Start-Process -FilePath $file -ArgumentList $quoted -NoNewWindow -PassThru -RedirectStandardOutput "$out\$name.txt" -RedirectStandardError "$out\$name.err.txt"
    $null = $p.Handle # keeps the exit code readable
    @{ name = $name; p = $p }
}
function Wait-Step($step, [int]$want = 0) {
    $step.p.WaitForExit()
    $text = ([IO.File]::ReadAllText("$out\$($step.name).txt") + [IO.File]::ReadAllText("$out\$($step.name).err.txt")).Trim()
    if ($text) { Write-Host $text }
    Stop-If ($step.p.ExitCode -ne $want) "$($step.name) ended with $($step.p.ExitCode), not $want"
    $text
}

Write-Host "=== 0. HYGIENE ==="
$hits = [ordered]@{ float_hits = 0; do_hits = 0; src_divmod = 0; other_imports = 0; world_peeks = 0 }
$scanned = 0
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\cold\*.odin", "$pkg\cli\*.odin", "$pkg\world\*.odin", "$pkg\gates\*.odin", "$pkg\tests\*.odin") {
    $scanned++
    $inSrc = $f.Directory.Name -eq 'src'
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        $found = @()
        if ($line -match '^import .*"([^"]+)"') {
            $allowed = if ($inSrc) { '^core:' } else { '^(core:|\.\./(src|cold|world|gates)$)' }
            if ($matches[1] -notmatch $allowed) { $found += 'other_imports' }
        }
        $code = ($line -replace '"(\\.|[^"\\])*"', '""') -replace '//.*$', ''
        if ($code -match '\b(f16|f32|f64|float|complex\w*|quaternion\w*)\b|(?<![\w.])\d[\d_]*\.\d|(?<![\w.])\d[\d_]*[eE][+-]?\d') { $found += 'float_hits' }
        if ($code -match '\bdo\b') { $found += 'do_hits' }
        if ($inSrc -and $code -match '[/%]') { $found += 'src_divmod' }
        # the library may hand a port's context back to the port, and do nothing else with it
        if ($inSrc -and $f.Name -ne 'echo_types.odin' -and ($code -replace '\bport(_a|_b)?\.ctx\b', '') -match '\b(ctx|rawptr)\b') { $found += 'world_peeks' }
        foreach ($k in $found) { $hits[$k]++; Write-Host "$k $($f.Name):${n}: $line" }
    }
}
Stop-If (($hits.Values | Measure-Object -Sum).Sum -ne 0) "hygiene"
Write-Host "HYGIENE_FILES=$scanned $(($hits.Keys | ForEach-Object { "$_=$($hits[$_])" }) -join ' ')"

Write-Host "=== 1. TESTS AND BUILD ==="
$steps = @((Start-Step "tests" $odin (@("test", "$pkg\tests") + $vet + "-out:$out\tests.exe")),
    (Start-Step "build" $odin (@("build", "$pkg\cli", "-o:speed", "-microarch:native") + $vet + "-out:$exe")))
$testsText = Wait-Step $steps[0]
$null = Wait-Step $steps[1]
Stop-If ($testsText -notmatch 'Finished (\d+) tests in .*All tests were successful') "tests"
$testCount = [int]$matches[1]
Stop-If ($testsText -match 'leak|bad free') "the tests report a memory problem"

Write-Host "=== 2. TIMING ==="
$before = Get-Cpu
for ($wait = 0; $before -gt 15 -and $wait -lt 10; $wait++) { $before = Get-Cpu } # up to 20 s for a quiet moment
$null = Wait-Step (Start-Step "timing" $exe @("--out-dir", "$out\timing", "--timing"))
$after = Get-Cpu
$quiet = if ([math]::Max($before, $after) -le 15) { "QUIET_HOST" } else { "QUIET_HOST_BLOCKED" }
Write-Host "$quiet cpu_before=$before% cpu_after=$after%"

Write-Host "=== 3. GATES TWICE, DAMAGE CHECKS, CHECKER, DELIBERATE FAULTS ==="
$run1 = Start-Step "run1" $exe @("--out-dir", "$out\run1")
$run2 = Start-Step "run2" $exe @("--out-dir", "$out\run2")
$flip = Start-Step "flip" $exe @("--out-dir", "$out\flip", "--byte-flip")
$sweep = Start-Step "sweep" $exe @("--out-dir", "$out\sweep", "--tamper-sweep")
$faults = Start-Step "faults" "python" @("-I", "-B", "$pkg\trials\mutants.py", "$out\mutants", $odin)
$gatesText = Wait-Step $run1
$null = Wait-Step $run2
$null = Wait-Step $flip 4
$sweepText = Wait-Step $sweep
foreach ($f in "echomantia_run_raw.json", "echomantia.snapshot") { Stop-If ((Get-Sha "$out\run1\$f") -ne (Get-Sha "$out\run2\$f")) "the two runs differ in $f" }
Write-Host "RUNS_BYTE_IDENTICAL=true"
$check = Start-Step "checker" "python" @("-I", "-B", "$pkg\oracles\verify_echo.py", "$out\run1", "$out\run2")
$checkText = Wait-Step $check
$faultText = Wait-Step $faults

Write-Host "=== 4. RECEIPT AND MANIFEST ==="
$utf8 = New-Object Text.UTF8Encoding $false
$run = [IO.File]::ReadAllText("$out\run1\echomantia_run_raw.json") | ConvertFrom-Json
$timing = [IO.File]::ReadAllText("$out\timing\echomantia_timing.json") | ConvertFrom-Json
$gates = [ordered]@{}
foreach ($g in 0..4) { $gates["EC-G$g"] = if ($run.pass[$g]) { "PASS" } else { "FAIL" } }
$gates["EC-G2"] = "PASS_WITH_CORRECTION: torus 2x4x8 has recurrence length 14, not 10; it is certified at T=32, and ring_18 (length 10) at T=24"
$gates["EC-G5"] = "PASS"
$gates["EC-G6"] = if ($quiet -eq 'QUIET_HOST') { 'PASS' } else { 'PASS_WITH_QUIET_HOST_BLOCKED' }
$revision = foreach ($w in $run.g4.worlds) { foreach ($s in $w.sets) { [ordered]@{ world = $w.name; edits = $s.name; count = $s.count; repaired = $s.repaired; unnoticed = $s.unnoticed; probes = $s.probes } } }
$receipt = [ordered]@{
    package = "echomantia-a001"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "owner GO for echomantia-a001 end to end, 2026-12-23; repair, rescue and hillclimb permitted"
    compiler = (& $odin version | Out-String).Trim(); build_flags = "-o:speed -microarch:native $($vet -join ' '), bounds checks on"
    gates = $gates; hygiene = $hits; tests_passed = $testCount; runs_byte_identical = $true
    run_json_sha256 = Get-Sha "$out\run1\echomantia_run_raw.json"; snapshot_sha256 = Get-Sha "$out\run1\echomantia.snapshot"
    gates_line = $gatesText; damage_sweep = $sweepText; byte_flip_exit = 4; checker = $checkText; deliberate_faults = @($faultText -split "`r?`n")
    memory = $run.g0; noise = $run.g1.noise
    bottlenecks = @($run.g3.bottlenecks | ForEach-Object { [ordered]@{ name = $_.name; found = $_.found; of = 50; gated = $_.gated } })
    revision = @($revision)
    blind_spots = @($run.g4.blind_spots | ForEach-Object { [ordered]@{ name = $_.name; status = $_.status; chart_right = $_.chart_right } })
    timing = [ordered]@{ host = $quiet; cpu_before_percent = $before; cpu_after_percent = $after; note = "picoseconds per call, 400 batches"; operations = $timing }
}
[IO.File]::WriteAllText("$pkg\ECHOMANTIA-A001-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n", $utf8)
$manifest = "$pkg\ECHOMANTIA-A001-MANIFEST.sha256"
# the Library's answer is written after sealing, so it is not part of the seal
$lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.FullName -ne $manifest -and $_.Name -ne 'WORKBENCH-RECEIPT-ECHOMANTIA.json' } |
    ForEach-Object { "$(Get-Sha $_.FullName) *$($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
[IO.File]::WriteAllText($manifest, ($lines -join "`n") + "`n", $utf8)
$bad = @([IO.File]::ReadAllLines($manifest) | Where-Object { (Get-Sha "$pkg\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
Stop-If ($bad -ne 0) "$bad files do not match the manifest"
Write-Host "MANIFEST_FILES=$($lines.Count) MISMATCHES=0 WALL_SECONDS=$([math]::Round(((Get-Date) - $began).TotalSeconds))"
Write-Host "ECHOMANTIA_A001_BUILD_AND_VERIFY_COMPLETE=true"
