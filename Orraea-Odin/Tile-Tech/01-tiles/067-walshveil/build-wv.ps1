# Builds and checks WALSHVEIL-A001 + OMEGA-V2: donor custody, hygiene, tests, timing, the gates twice, storage damage, the
# independent checker and the deliberate faults. Then writes the receipts and manifests. Stops with a nonzero code at the
# first failure. The deliberate faults take about two minutes; -SkipFaults leaves them out and then nothing is sealed.
param([switch]$SkipFaults)
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$home_ = Split-Path $pkg
$out = "C:\orraea-odin-target\walshveil"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$exe = "$out\walshveil.exe"
$collection = "-collection:kitsune=$home_\kitsune-fst\src"
$vet = "-vet", "-vet-packages:main,walshveil,walshveil_gates,walshveil_cold,walshveil_tests", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
$began = Get-Date
$utf8 = New-Object Text.UTF8Encoding $false
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Stop-If([bool]$bad, [string]$why) { if ($bad) { Write-Host "FAILED: $why"; exit 1 } }
function Get-Cpu { [math]::Round((Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples 2 | ForEach-Object { $_.CounterSamples[0].CookedValue } | Measure-Object -Average).Average, 1) }
function Start-Step([string]$name, [string]$file, [string[]]$arguments) {
    $quoted = $arguments | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } }
    $p = Start-Process -FilePath $file -ArgumentList $quoted -NoNewWindow -PassThru -RedirectStandardOutput "$out\$name.txt" -RedirectStandardError "$out\$name.err.txt"
    $null = $p.Handle # keeps the exit code readable
    @{ name = $name; p = $p; from = Get-Date }
}
function Wait-Step($step, [int]$want = 0) {
    $step.p.WaitForExit()
    $text = ([IO.File]::ReadAllText("$out\$($step.name).txt") + [IO.File]::ReadAllText("$out\$($step.name).err.txt")).Trim()
    if ($text) { Write-Host $text }
    Stop-If ($step.p.ExitCode -ne $want) "$($step.name) ended with $($step.p.ExitCode), not $want"
    $text
}
function Write-Json([string]$name, $value) { [IO.File]::WriteAllText("$pkg\$name", (($value | ConvertTo-Json -Depth 8) -replace "`r`n", "`n") + "`n", $utf8) }
function Get-Files([IO.FileInfo[]]$files, [string]$root) {
    @($files | ForEach-Object { [ordered]@{ path = $_.FullName.Substring($root.Length + 1).Replace('\', '/'); bytes = $_.Length; sha256 = Get-Sha $_.FullName } } | Sort-Object { $_.path })
}
function Get-Donors {
    $files = @(Get-ChildItem -File "$home_\mnemosyne-bc01\src\*.odin") + @(Get-Item "$home_\paladin\src\bch64.odin", "$home_\exuvia\src\exuvia_dark_ebch.odin", "$home_\symphonia\src\chroma.odin", "$home_\symphonia\cold\cold.odin") + @(Get-ChildItem -File -Recurse "$home_\kitsune-fst\src\*.odin")
    Get-Files $files $home_
}

Write-Host "=== 0. CUSTODY AND HYGIENE ==="
$donors = Get-Donors
$hits = [ordered]@{ float_hits = 0; do_hits = 0; src_divmod = 0; src_context = 0; other_imports = 0 }
$scanned = 0
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\cold\*.odin", "$pkg\cli\*.odin", "$pkg\gates\*.odin", "$pkg\tests\*.odin") {
    $scanned++
    $inSrc = $f.Directory.Name -eq 'src'
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        $found = @()
        if ($line -match '^import .*"([^"]+)"') {
            $allowed = if ($inSrc) { '^core:math/bits$' } elseif ($f.Name -eq 'mnemosyne_frame.odin') { '^(core:|\.\./\.\./mnemosyne-bc01/src$)' } else { '^(core:|\.\./(src|cold|gates)$)' }
            if ($matches[1] -notmatch $allowed) { $found += 'other_imports' }
        }
        $code = ($line -replace '"(\\.|[^"\\])*"', '""') -replace '//.*$', ''
        if ($code -match '\b(f16|f32|f64|float|complex\w*|quaternion\w*)\b|(?<![\w.])\d[\d_]*\.\d|(?<![\w.])\d[\d_]*[eE][+-]?\d') { $found += 'float_hits' }
        if ($code -match '\bdo\b') { $found += 'do_hits' }
        if ($inSrc -and $code -match '[/%]') { $found += 'src_divmod' }
        # every core procedure is contextless and none asks for a context, so none can reach an allocator
        if ($inSrc -and ($code -match '\bcontext\b|\b(make|new|append|delete|free)\(' -or ($code -match '::.*\bproc\b' -and $line -notmatch 'proc "contextless"'))) { $found += 'src_context' }
        foreach ($k in $found) { $hits[$k]++; Write-Host "$k $($f.Name):${n}: $line" }
    }
}
Stop-If (($hits.Values | Measure-Object -Sum).Sum -ne 0) "hygiene"
Write-Host "HYGIENE_FILES=$scanned $(($hits.Keys | ForEach-Object { "$_=$($hits[$_])" }) -join ' ')"
$fixture = Wait-Step (Start-Step "inherited" "python" @("-I", "-B", "$pkg\fixtures\inherited\walshveil_pass2_crucible.py"))
$null = Wait-Step (Start-Step "fixture" "python" @("-I", "-B", "$pkg\fixtures\make_pass2_fixture.py", "$out\pass2_inputs.i8.bin"))
Stop-If ((Get-Sha "$out\pass2_inputs.i8.bin") -ne (Get-Sha "$pkg\fixtures\inherited\pass2_inputs.i8.bin")) "the inherited inputs do not rebuild"

Write-Host "=== 1. TESTS AND BUILD ==="
$build = Start-Step "build" $odin (@("build", "$pkg\cli", $collection, "-o:speed", "-microarch:native") + $vet + "-out:$exe")
$tests = Start-Step "tests" $odin (@("test", "$pkg\tests", $collection) + $vet + "-out:$out\tests.exe")
$null = Wait-Step $build
$buildSeconds = [math]::Round(($build.p.ExitTime - $build.from).TotalSeconds, 1)
$testsText = Wait-Step $tests
Stop-If ($testsText -notmatch 'Finished (\d+) tests in .*All tests were successful') "tests"
$testCount = [int]$matches[1]
Stop-If ($testsText -match 'leak|bad free') "the tests report a memory problem"

Write-Host "=== 2. TIMING ON THE FINAL POPULATION ==="
$before = Get-Cpu
for ($wait = 0; $before -gt 15 -and $wait -lt 10; $wait++) { $before = Get-Cpu } # up to 20 s for a quiet moment
$null = Wait-Step (Start-Step "timing" $exe @("final", "$out\timing"))
$after = Get-Cpu
$quiet = if ([math]::Max($before, $after) -le 15) { "QUIET_HOST" } else { "QUIET_HOST_BLOCKED" }
Write-Host "$quiet cpu_before=$before% cpu_after=$after%"

Write-Host "=== 3. GATES TWICE, STORAGE, CHECKER, DELIBERATE FAULTS ==="
$run1 = Start-Step "run1" $exe @("gates", "$out\run1")
$run2 = Start-Step "run2" $exe @("gates", "$out\run2")
$cold = Start-Step "cold" $exe @("cold", "$out\cold")
$flip = Start-Step "flip" $exe @("flip", "$out\flip")
$sweep = Start-Step "sweep" $exe @("sweep", "$out\sweep")
if (-not $SkipFaults) { $faults = Start-Step "faults" "python" @("-I", "-B", "$pkg\trials\mutants.py", "$out\mutants", $odin) }
$gatesText = Wait-Step $run1
$null = Wait-Step $run2
$coldText = Wait-Step $cold
$loadText = Wait-Step (Start-Step "load" $exe @("load", "$out\cold")) # another process goes on
Stop-If ($loadText -notmatch 'COLD_CONTINUED=true') "the stored schedule does not continue"
$flipText = Wait-Step $flip 4
$sweepText = Wait-Step $sweep
foreach ($f in "gates.json", "cases.jsonl") { Stop-If ((Get-Sha "$out\run1\$f") -ne (Get-Sha "$out\run2\$f")) "the two runs differ in $f" }
Write-Host "RUNS_BYTE_IDENTICAL=true"
$checkText = Wait-Step (Start-Step "checker" "python" @("-I", "-B", "$pkg\oracles\verify_wv.py", "$out\run1", "$home_\paladin\src\bch64.odin"))
if ($SkipFaults) { Write-Host "NOT SEALED: the deliberate faults were left out"; exit 0 }
$faultText = Wait-Step $faults
$donorsAfter = Get-Donors
Stop-If (($donors | ConvertTo-Json -Depth 4) -ne ($donorsAfter | ConvertTo-Json -Depth 4)) "a donor file changed during the build"

Write-Host "=== 4. RECEIPTS AND MANIFESTS ==="
$run = [IO.File]::ReadAllText("$out\run1\gates.json") | ConvertFrom-Json
$timing = [IO.File]::ReadAllText("$out\timing\timing.json") | ConvertFrom-Json
$negative = [IO.File]::ReadAllText("$pkg\NEGATIVE-RESULTS.json") | ConvertFrom-Json
$gates = foreach ($g in $run.gates) {
    $verdict = $g.verdict; $note = $g.note; $evidence = "gates.json: $($g.checks) checks, $($g.failures) failures"
    switch ($g.id) {
        "WV-G00" { $verdict = "PASS"; $evidence = "clean build with warnings as errors; compile-time size and alignment assertions; $($donors.Count) donor files unchanged across the build" }
        "WV-G01" { $evidence += "; $scanned files scanned: no float, no do, no divide or remainder, no context, no foreign import in src" }
        "WV-G29" { $evidence += "; the stored half of a schedule finished in a second process" }
        "WV-G30" { $evidence += "; $loadText" }
        "WV-G31" { $evidence += "; $sweepText; a flipped byte exits with 4" }
        "WV-G32" { $verdict = if ($quiet -eq "QUIET_HOST") { "PASS" } else { "PARTIAL" }; $evidence = "benchmarks/final.json"; if ($quiet -ne "QUIET_HOST") { $note = "QUIET_HOST_BLOCKED: other work was running (cpu $before% before, $after% after), so the times are indicative only" } }
        "WV-G33" { $verdict = "PASS"; $evidence = "NEGATIVE-RESULTS.json: $(@($negative.results).Count) entries" }
        "WV-G34" { $verdict = "PARTIAL"; $evidence = "ARTIFACT-MANIFEST.json, checked by reading back"; $note = "sealed; registration happens after sealing and is recorded in WORKBENCH-RECEIPT-WALSHVEIL.json, outside the seal" }
    }
    [ordered]@{ id = $g.id; name = $g.name; verdict = $verdict; note = $note; evidence = $evidence; measured = $g.measured }
}
[IO.File]::WriteAllText("$pkg\benchmarks\final.json", [IO.File]::ReadAllText("$out\timing\timing.json"), $utf8)
Copy-Item "$out\run1\gates.json", "$out\run1\cases.jsonl", "$out\inherited.txt" "$pkg\receipts\" -Force
Write-Json "GATE-RECEIPT.json" ([ordered]@{
        package = "walshveil"; editions = "WALSHVEIL-A001 + WALSHVEIL-OMEGA-V2"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
        charter = "OWNER GO WALSHVEIL, 2026-12-23"; compiler = (& $odin version | Out-String).Trim(); build_flags = "-o:speed -microarch:native $($vet -join ' '), bounds checks on"; build_seconds = $buildSeconds
        binary_sha256 = Get-Sha $exe; binary_bytes = (Get-Item $exe).Length; gates = @($gates); hygiene = $hits; tests_passed = $testCount; runs_byte_identical = $true
        run_sha256 = [ordered]@{ gates = Get-Sha "$out\run1\gates.json"; cases = Get-Sha "$out\run1\cases.jsonl" }
        gates_line = $gatesText; checker = $checkText; deliberate_faults = @($faultText -split "`r?`n"); timing_host = [ordered]@{ verdict = $quiet; cpu_before_percent = $before; cpu_after_percent = $after }
    })
Write-Json "COLD-H-RECEIPT.json" ([ordered]@{
        abi = "0x00020500"; format = "WALSHVEIL state (SHA-256 over the body) inside a Mnemosyne cold image and manifest"; stored = $coldText; continued_in_another_process = $loadText
        horizons = "H0, H1 and H32 from probes 0, 1, 31 and 63: same result, energy and receipt root as the uninterrupted run"
        file_sweep = $sweepText; file_sweep_coverage = "every byte of both files with one changed bit each, cuts every 97 bytes, one added byte, an interrupted write"
        state_sweep = "every byte of a 42-block state image with one changed bit, cuts every 7 bytes, five false states under a correct digest"; tamper_exit_code = 4; tamper_text = $flipText
        not_covered = "changes of several bytes at once; an attacker who recomputes the digests, which carry no key"
    })
$skip = "SOURCE-MANIFEST.json", "ARTIFACT-MANIFEST.json", "WORKBENCH-RECEIPT-WALSHVEIL.json"
$sources = Get-ChildItem -File -Recurse "$pkg\src", "$pkg\cold", "$pkg\gates", "$pkg\cli", "$pkg\tests", "$pkg\oracles", "$pkg\trials", "$pkg\fixtures", "$pkg\build-wv.ps1"
Write-Json "SOURCE-MANIFEST.json" ([ordered]@{ files = Get-Files $sources $pkg; donors = $donors })
$all = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.Name -notin $skip[1..2] }
Write-Json "ARTIFACT-MANIFEST.json" ([ordered]@{ note = "every file of the package except this one and the Workbench receipt, which is written after sealing"; files = Get-Files $all $pkg })
$sealed = ([IO.File]::ReadAllText("$pkg\ARTIFACT-MANIFEST.json") | ConvertFrom-Json).files
$bad = @($sealed | Where-Object { (Get-Sha "$pkg\$($_.path)") -ne $_.sha256 }).Count
Stop-If ($bad -ne 0) "$bad files do not match the manifest"
Write-Host "$(($gates | Group-Object { $_.verdict } | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ' ') MANIFEST_FILES=$($sealed.Count) MISMATCHES=0 WALL_SECONDS=$([math]::Round(((Get-Date) - $began).TotalSeconds))"
Write-Host "WALSHVEIL_BUILD_AND_VERIFY_COMPLETE=true"
