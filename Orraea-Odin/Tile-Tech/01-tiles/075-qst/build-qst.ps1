# Builds and checks QST-A001 and its V2: hygiene, tests, timing, the gates twice, snapshot damage, the independent checker
# and the deliberate faults; then writes the receipt and the manifest. Stops with a nonzero code at the first failure.
# -SkipFaults leaves the deliberate faults out and seals nothing.
param([switch]$SkipFaults)
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\qst"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$exe = "$out\qst.exe"
$vet = "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
$began = Get-Date
$utf8 = New-Object Text.UTF8Encoding $false
$script:cpu = @{}
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Stop-If([bool]$bad, [string]$why) { if ($bad) { Write-Host "FAILED: $why"; exit 1 } }
function Start-Step([string]$name, [string]$file, [string[]]$arguments) {
    $quoted = $arguments | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } }
    $p = Start-Process -FilePath $file -ArgumentList $quoted -NoNewWindow -PassThru -RedirectStandardOutput "$out\$name.txt" -RedirectStandardError "$out\$name.err.txt"
    $null = $p.Handle # keeps the exit code readable
    @{ name = $name; p = $p }
}
function Wait-Step($step, [int]$want = 0) {
    $step.p.WaitForExit()
    $script:cpu[$step.name] = [math]::Round($step.p.TotalProcessorTime.TotalSeconds, 1)
    $text = ([IO.File]::ReadAllText("$out\$($step.name).txt") + [IO.File]::ReadAllText("$out\$($step.name).err.txt")).Trim()
    if ($text) { Write-Host $text }
    Stop-If ($step.p.ExitCode -ne $want) "$($step.name) ended with $($step.p.ExitCode), not $want"
    $text
}

Write-Host "=== 1. HYGIENE ==="
$hits = [ordered]@{ float_hits = 0; do_hits = 0; src_divmod = 0; other_imports = 0; src_context = 0 }
$scanned = 0
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\v2\*.odin", "$pkg\cold\*.odin", "$pkg\cli\*.odin", "$pkg\tests\*.odin") {
    $scanned++
    $kernel = $f.Directory.Name -in 'src', 'v2'
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        $found = @()
        if ($line -match '^(foreign )?import .*"([^"]+)"' -and $matches[2] -notmatch '^(core:[\w/]+|\.\./(src|v2|cold)|system:Kernel32\.lib)$') { $found += 'other_imports' }
        $code = ($line -replace '"(\\.|[^"\\])*"', '""') -replace '//.*$', ''
        if ($code -match '\b(f16|f32|f64|float|complex\w*|quaternion\w*)\b|(?<![\w.])\d[\d_]*\.\d|(?<![\w.])\d[\d_]*[eE][+-]?\d') { $found += 'float_hits' }
        if ($code -match '\bdo\b') { $found += 'do_hits' }
        if ($kernel -and $code -match '[/%]') { $found += 'src_divmod' }
        if ($kernel -and ($code -match '\bcontext\b|\b(make|new|append|delete|free)\(' -or ($code -match '::.*\bproc\b' -and $line -notmatch 'proc "contextless"'))) { $found += 'src_context' }
        foreach ($k in $found) { $hits[$k]++; Write-Host "$k $($f.Name):${n}: $line" }
    }
}
Stop-If (($hits.Values | Measure-Object -Sum).Sum -ne 0) "hygiene"
Write-Host "HYGIENE_FILES=$scanned $(($hits.Keys | ForEach-Object { "$_=$($hits[$_])" }) -join ' ')"

Write-Host "=== 2. BUILD, TESTS, TIMING ==="
$build = Start-Step "build" $odin (@("build", "$pkg\cli", "-o:speed", "-microarch:native") + $vet + "-out:$exe")
$tests = Start-Step "tests" $odin (@("test", "$pkg\tests") + $vet + "-out:$out\tests.exe")
$inherited = Start-Step "inherited" "python" @("-I", "-B", "$pkg\fixtures\inherited\qst_pass2_crucible.py")
$null = Wait-Step $build
$testsText = Wait-Step $tests
Stop-If ($testsText -notmatch 'Finished (\d+) tests in .*All tests were successful' -or $testsText -match 'leak|bad free') "tests"
$testCount = [int]$matches[1]
if (-not $testCount) { $testCount = [int][regex]::Match($testsText, 'Finished (\d+) tests').Groups[1].Value }
$inherited.p.WaitForExit()
Stop-If ($inherited.p.ExitCode -ne 0 -or [IO.File]::ReadAllText("$out\inherited.txt").Replace("`r", "") -ne [IO.File]::ReadAllText("$pkg\fixtures\inherited\pass2_output.txt").Replace("`r", "")) "the Pass II script no longer prints what it did"
$timingText = Wait-Step (Start-Step "timing" $exe @("$out\timing", "--timing"))

Write-Host "=== 3. GATES TWICE, SNAPSHOT DAMAGE, CHECKER, DELIBERATE FAULTS ==="
$run1 = Start-Step "run1" $exe @("$out\run1")
$run2 = Start-Step "run2" $exe @("$out\run2")
$flip = Start-Step "flip" $exe @("$out\flip", "--byte-flip")
$sweep = Start-Step "sweep" $exe @("$out\sweep", "--tamper-sweep")
$gatesText = Wait-Step $run1
$null = Wait-Step $run2
$flipText = Wait-Step $flip 4
$sweepText = Wait-Step $sweep
Stop-If ((Get-Sha "$out\run1\qst_run_raw.json") -ne (Get-Sha "$out\run2\qst_run_raw.json")) "the two runs differ"
Write-Host "RUNS_BYTE_IDENTICAL=true"
$checker = Start-Step "checker" "python" @("-I", "-B", "$pkg\oracles\verify_qst.py", "$out\run1")
if (-not $SkipFaults) { $faults = Start-Step "faults" "python" @("-I", "-B", "$pkg\trials\mutants.py", "$out\mutants", $odin) }
$checkText = Wait-Step $checker
if ($SkipFaults) { Write-Host "NOT SEALED: the deliberate faults were left out"; exit 0 }
$faultText = Wait-Step $faults
for ($again = 0; $again -lt 3 -and [IO.File]::ReadAllText("$out\timing\timing.json") -notmatch '"QUIET_HOST"'; $again++) { $timingText = Wait-Step (Start-Step "timing" $exe @("$out\timing", "--timing")) } # a busy host gets another chance

Write-Host "=== 4. RECEIPT AND MANIFEST ==="
$run = [IO.File]::ReadAllText("$out\run1\qst_run_raw.json") | ConvertFrom-Json
$timing = [IO.File]::ReadAllText("$out\timing\timing.json") | ConvertFrom-Json
New-Item -ItemType Directory -Force -Path "$pkg\receipts" | Out-Null
Copy-Item "$out\run1\qst_run_raw.json", "$out\timing\timing.json" "$pkg\receipts\" -Force
$gates = foreach ($g in $run.gates) {
    $verdict = if ($g.failures -eq 0 -and $g.checks -gt 0) { "PASS" } else { "FAIL" }
    $note = ""
    if ($g.gate -like "QST-G6*" -and $timing.host -ne "QUIET_HOST") { $verdict = "PARTIAL"; $note = "QUIET_HOST_BLOCKED: other work was running, so the times are indicative only" }
    [ordered]@{ gate = $g.gate; verdict = $verdict; checks = $g.checks; failures = $g.failures; note = $note }
}
$receipt = [ordered]@{
    package = "qst-a001"; includes = "QST-A001 and QST-V2"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "OWNER GO qst-a001, 2026-12-24"; compiler = (& $odin version | Out-String).Trim(); build_flags = "-o:speed -microarch:native $($vet -join ' '), bounds checks on"
    binary_sha256 = Get-Sha $exe; gates = @($gates); hygiene = $hits; hygiene_files = $scanned; tests_passed = $testCount; runs_byte_identical = $true; run_sha256 = Get-Sha "$out\run1\qst_run_raw.json"
    gates_line = $gatesText; byte_flip = "$flipText, exit code 4"; tamper_sweep = $sweepText; checker = $checkText; deliberate_faults = @($faultText -split "`r?`n")
    timing_host = $timing.host; timing_peak_working_set_bytes = $timing.peak_working_set_bytes
    cpu_seconds = $script:cpu; cpu_note = "own time of each command; the checker and the fault trials start child processes that are not counted"
    wall_seconds = [math]::Round(((Get-Date) - $began).TotalSeconds)
}
[IO.File]::WriteAllText("$pkg\QST-A001-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n", $utf8)
$skip = "QST-A001-MANIFEST.sha256", "WORKBENCH-RECEIPT-QST.json"
$lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.Name -notin $skip } | ForEach-Object { "$(Get-Sha $_.FullName)  $($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
[IO.File]::WriteAllText("$pkg\QST-A001-MANIFEST.sha256", ($lines -join "`n") + "`n", $utf8)
$bad = @([IO.File]::ReadAllLines("$pkg\QST-A001-MANIFEST.sha256") | Where-Object { (Get-Sha "$pkg\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
Stop-If ($bad -ne 0) "$bad files do not match the manifest"
Write-Host "$(($gates | Group-Object { $_.verdict } | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ' ') MANIFEST_FILES=$(@($lines).Count) MISMATCHES=0 WALL_SECONDS=$($receipt.wall_seconds)"
Write-Host "QST_BUILD_AND_VERIFY_COMPLETE=true"
