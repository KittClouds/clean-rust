# Builds and checks ACT-LAW-A002: hygiene, build, tests, the gates twice, file damage, the independent checker, the
# planted faults, the attacks and quiet-host timing; then writes the receipt and the manifest. Stops at the first failure.
# -SkipFaults leaves the planted faults out and seals nothing.
param([switch]$SkipFaults)
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\act_law-a002"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$exe = "$out\act-law.exe"
$flags = "-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
$began = Get-Date
$utf8 = New-Object Text.UTF8Encoding $false
New-Item -ItemType Directory -Force -Path $out | Out-Null

# A job object around this script counts the processor time of every process it starts, their children included.
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class Job {
  [StructLayout(LayoutKind.Sequential)] public struct Accounting { public long User, Kernel, A, B; public uint Faults, Total, Active, Dead; }
  [StructLayout(LayoutKind.Sequential)] public struct Limits { public long A, B; public uint Flags; public UIntPtr Min, Max; public uint Procs; public UIntPtr Affinity; public uint Priority, Class; public long C, D, E, F, G, H; public UIntPtr ProcessLimit, JobLimit, PeakProcess, PeakJob; }
  [DllImport("kernel32.dll")] static extern IntPtr CreateJobObject(IntPtr a, string n);
  [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr j, IntPtr p);
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
  [DllImport("kernel32.dll")] static extern bool QueryInformationJobObject(IntPtr j, int c, out Accounting i, int n, IntPtr r);
  [DllImport("kernel32.dll")] static extern bool QueryInformationJobObject(IntPtr j, int c, out Limits i, int n, IntPtr r);
  static IntPtr job;
  public static bool Start() { job = CreateJobObject(IntPtr.Zero, null); return AssignProcessToJobObject(job, GetCurrentProcess()); }
  public static double CpuSeconds() { Accounting a; QueryInformationJobObject(job, 1, out a, Marshal.SizeOf(typeof(Accounting)), IntPtr.Zero); return (a.User + a.Kernel) / 1e7; }
  public static ulong PeakProcessBytes() { Limits l; QueryInformationJobObject(job, 9, out l, Marshal.SizeOf(typeof(Limits)), IntPtr.Zero); return l.PeakProcess.ToUInt64(); }
}
"@
$counted = [Job]::Start()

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
    $text = ([IO.File]::ReadAllText("$out\$($step.name).txt") + [IO.File]::ReadAllText("$out\$($step.name).err.txt")).Trim()
    if ($text) { Write-Host $text }
    Stop-If ($step.p.ExitCode -ne $want) "$($step.name) ended with $($step.p.ExitCode), not $want"
    $text
}

Write-Host "=== 1. HYGIENE ==="
$hits = [ordered]@{ float_hits = 0; do_hits = 0; div_mod_hits = 0; other_imports = 0 }
$scanned = 0
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\cold\*.odin", "$pkg\cli\*.odin") {
    $scanned++
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        $found = @()
        if ($line -match '^(foreign )?import .*"([^"]+)"' -and $matches[2] -notmatch '^(core:[\w/]+|\.\./(src|cold)|system:Kernel32\.lib)$') { $found += 'other_imports' }
        $code = ($line -replace '"(\\.|[^"\\])*"', '""') -replace '//.*$', ''
        if ($code -match '\b(f16|f32|f64|float)\b|(?<![\w.])\d[\d_]*\.\d|(?<![\w.])\d[\d_]*[eE][+-]?\d') { $found += 'float_hits' }
        if ($code -match '\bdo\b') { $found += 'do_hits' }
        if ($f.Directory.Name -eq 'src' -and $code -match '[/%]') { $found += 'div_mod_hits' }
        foreach ($k in $found) { $hits[$k]++; Write-Host "$k $($f.Name):${n}: $line" }
    }
}
Stop-If (($hits.Values | Measure-Object -Sum).Sum -ne 0) "hygiene"
Write-Host "HYGIENE_FILES=$scanned $(($hits.Keys | ForEach-Object { "$_=$($hits[$_])" }) -join ' ')"

Write-Host "=== 2. BUILD AND TESTS ==="
$build = Start-Step "build" $odin (@("build", "$pkg\cli") + $flags + "-out:$exe")
$tests = Start-Step "tests" $odin (@("test", "$pkg\tests") + $flags + "-out:$out\tests.exe")
$null = Wait-Step $build
$testsText = Wait-Step $tests
Stop-If ($testsText -notmatch 'Finished (\d+) tests in' -or $testsText -notmatch 'All tests were successful' -or $testsText -match 'leak|bad free') "tests"
$testCount = [int][regex]::Match($testsText, 'Finished (\d+) tests').Groups[1].Value

$toolPeak = [Job]::PeakProcessBytes() # so far only this script, the compiler and the test run
Write-Host "COMPILER_AND_TESTS_PEAK_PROCESS_MIB=$([math]::Round($toolPeak / 1MB))"

Write-Host "=== 3. GATES TWICE, SNAPSHOT DAMAGE, CHECKER ==="
$run1 = Start-Step "run1" $exe @("$out\run1")
$run2 = Start-Step "run2" $exe @("$out\run2")
$gatesText = Wait-Step $run1
$null = Wait-Step $run2
foreach ($file in "act_law_run_raw.json", "act_law_snapshot.bin") { Stop-If ((Get-Sha "$out\run1\$file") -ne (Get-Sha "$out\run2\$file")) "the two runs differ in $file" }
Write-Host "RUNS_BYTE_IDENTICAL=true"
$flipText = Wait-Step (Start-Step "flip" $exe @("$out\run1", "--byte-flip")) 4
$sweep = Start-Step "sweep" $exe @("$out\run1", "--tamper-sweep")
$checker = Start-Step "checker" "python" @("-I", "-B", "$pkg\oracles\verify_act_law.py", "$out\run1")
$sweepText = Wait-Step $sweep
$checkText = Wait-Step $checker

Write-Host "=== 4. TIMING ==="
$timingText = ""
for ($again = 0; $again -lt 3; $again++) {
    $timingText = Wait-Step (Start-Step "timing" $exe @("$out\timing", "--timing"))
    if ($timingText -notmatch 'QUIET_HOST_BLOCKED') { break }
}
# Everything the specification asks for ends here. What follows is the builder's own attempt to break it.
$asked = [ordered]@{ cpu_seconds = [math]::Round([Job]::CpuSeconds(), 1); wall_seconds = [math]::Round(((Get-Date) - $began).TotalSeconds); largest_process_peak_commit_bytes = [Job]::PeakProcessBytes() }
Write-Host "ASKED_PART CPU_SECONDS=$($asked.cpu_seconds) WALL_SECONDS=$($asked.wall_seconds) PEAK_PROCESS_MIB=$([math]::Round($asked.largest_process_peak_commit_bytes / 1MB))"

Write-Host "=== 5. ATTACKS AND PLANTED FAULTS ==="
# The sealed a001 beside this one: its package is renamed in a copy so that both fit into one program.
New-Item -ItemType Directory -Force -Path "$out\old\src" | Out-Null
foreach ($f in Get-ChildItem -File "$pkg\..\act_law\src\*.odin") { [IO.File]::WriteAllText("$out\old\src\$($f.Name)", ([IO.File]::ReadAllText($f.FullName) -replace '(?m)^package act_law\r?$', 'package act_law_old'), $utf8) }
$drawn = Start-Step "drawn_build" $odin (@("build", "$pkg\trials\drawn.odin", "-file") + $flags + "-out:$out\drawn.exe")
$same = Start-Step "same_build" $odin (@("build", "$pkg\trials\same_as_a001.odin", "-file", "-collection:old=$out\old") + $flags + "-out:$out\same.exe")
$null = Wait-Step $drawn
$null = Wait-Step $same
$sameText = Wait-Step (Start-Step "same" "$out\same.exe" @("run"))
# 24301 is 0x5eed, the cases of a001's own attack; 62693 was not used before the source was fixed.
$parts = "exact,2,24301,200", "exact,2,62693,200", "exact,3,24301,200", "exact,3,62693,200", "exact,1,604,200", "noise,0,501,400", "noise,1,502,400", "noisy,1,602,60", "noisy,2,601,60", "composite,2,605,50", "ramp,3,606,30"
$attackText = $sameText + "`n" + (Wait-Step (Start-Step "attacks" "python" (@("-I", "-B", "$pkg\trials\shard.py", "$out\drawn.exe", "10") + $parts)))
$faultText = ""
if (-not $SkipFaults) { $faultText = Wait-Step (Start-Step "faults" "python" @("-I", "-B", "$pkg\trials\mutants.py", "$out\mutants", $odin)) }
if ($SkipFaults) { Write-Host "NOT SEALED: the planted faults were left out"; exit 0 }

Write-Host "=== 6. RECEIPT AND MANIFEST ==="
$cpu = [math]::Round([Job]::CpuSeconds(), 1)
$peak = [Job]::PeakProcessBytes()
$wall = [math]::Round(((Get-Date) - $began).TotalSeconds)
New-Item -ItemType Directory -Force -Path "$pkg\receipts" | Out-Null
Copy-Item "$out\run1\act_law_run_raw.json", "$out\run1\act_law_snapshot.bin", "$out\timing\timing.json" "$pkg\receipts\" -Force
[IO.File]::WriteAllText("$pkg\receipts\attacks.txt", ($attackText -replace "`r`n", "`n") + "`n", $utf8)
$run = [IO.File]::ReadAllText("$out\run1\act_law_run_raw.json") | ConvertFrom-Json
$timing = [IO.File]::ReadAllText("$out\timing\timing.json") | ConvertFrom-Json
$receipt = [ordered]@{
    package = "act-law-a002"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "Owner, 2026-12-24: Try pair refitting (on the build specification act-law-a001)"; compiler = (& $odin version | Out-String).Trim(); build_flags = "$($flags -join ' '), bounds checks on"
    binary_sha256 = Get-Sha $exe; hygiene = $hits; hygiene_files = $scanned; tests_passed = $testCount; gates_failed = $run.gates_failed; checks = $run.checks; records = $run.records; chain_head = $run.chain_head
    runs_byte_identical = $true; run_sha256 = Get-Sha "$out\run1\act_law_run_raw.json"; snapshot_sha256 = Get-Sha "$out\run1\act_law_snapshot.bin"
    gates = @($gatesText -split "`r?`n"); byte_flip = "$flipText (exit 4)"; tamper_sweep = $sweepText; checker = $checkText; planted_faults = @($faultText -split "`r?`n")
    timing_host = $timing.host; timing_peak_working_set_bytes = $timing.peak_working_set_bytes
    cpu_counted_by_job_object = $counted; compiler_and_tests_peak_commit_bytes = $toolPeak; asked_part = $asked
    asked_part_within_budget = [ordered]@{ cpu_300 = ($asked.cpu_seconds -le 300); wall_600 = ($asked.wall_seconds -le 600); memory_512mib = ($asked.largest_process_peak_commit_bytes -le 512MB) }
    with_attacks_and_faults = [ordered]@{ cpu_seconds = $cpu; wall_seconds = $wall; largest_process_peak_commit_bytes = $peak; within_budget = ($cpu -le 300 -and $wall -le 600 -and $peak -le 512MB) }
}
[IO.File]::WriteAllText("$pkg\ACT-LAW-A002-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n", $utf8)
$skip = "ACT-LAW-A002-MANIFEST.sha256", "WORKBENCH-RECEIPT-ACT-LAW.json"
$lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.Name -notin $skip } | ForEach-Object { "$(Get-Sha $_.FullName)  $($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
[IO.File]::WriteAllText("$pkg\ACT-LAW-A002-MANIFEST.sha256", ($lines -join "`n") + "`n", $utf8)
$bad = @([IO.File]::ReadAllLines("$pkg\ACT-LAW-A002-MANIFEST.sha256") | Where-Object { (Get-Sha "$pkg\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
Stop-If ($bad -ne 0) "$bad files do not match the manifest"
Write-Host "MANIFEST_FILES=$(@($lines).Count) MISMATCHES=0 CPU_SECONDS=$cpu WALL_SECONDS=$wall PEAK_PROCESS_MIB=$([math]::Round($peak / 1MB)) COUNTED=$counted"
Write-Host "ACT_LAW_BUILD_AND_VERIFY_COMPLETE=true"
