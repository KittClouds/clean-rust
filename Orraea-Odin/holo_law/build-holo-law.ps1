# Builds and checks HOLO-LAW-A001: hygiene, neighbours untouched, build, tests, the gates twice, file damage, the
# independent checker, quiet-host timing, the reference script on the same nets and the planted faults; then writes the
# receipt and the manifest. Stops at the first failure. -SkipFaults leaves the planted faults out and seals nothing.
param([switch]$SkipFaults)
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\holo_law"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$exe = "$out\holo-law.exe"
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
  [StructLayout(LayoutKind.Sequential)] public struct Memory { public uint Size, Faults; public UIntPtr PeakWorkingSet, WorkingSet, A, B, C, D, Pagefile, PeakPagefile; }
  [DllImport("psapi.dll")] static extern bool GetProcessMemoryInfo(IntPtr p, out Memory m, uint n);
  public static ulong PeakWorkingSet(IntPtr p) { Memory m; uint n = (uint)Marshal.SizeOf(typeof(Memory)); return GetProcessMemoryInfo(p, out m, n) ? m.PeakWorkingSet.ToUInt64() : 0; }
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
$rss = [ordered]@{} # peak resident MiB of each program started here; its own children are not in it
function Wait-Step($step, [int]$want = 0) {
    $step.p.WaitForExit()
    $rss[$step.name] = [math]::Round([Job]::PeakWorkingSet($step.p.Handle) / 1MB, 1)
    $text = ([IO.File]::ReadAllText("$out\$($step.name).txt") + [IO.File]::ReadAllText("$out\$($step.name).err.txt")).Trim()
    if ($text) { Write-Host $text }
    Stop-If ($step.p.ExitCode -ne $want) "$($step.name) ended with $($step.p.ExitCode), not $want"
    $text
}

Write-Host "=== 1. HYGIENE AND NEIGHBOURS ==="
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

# The frozen neighbours: those with a manifest still are what it says; all are hashed again at the end.
$frozen = 0
foreach ($m in Get-ChildItem -File "$pkg\..\xbar_law*\*-MANIFEST.sha256", "$pkg\..\act_law*\*-MANIFEST.sha256", "$pkg\..\bnd_law\*-MANIFEST.sha256") {
    foreach ($line in [IO.File]::ReadAllLines($m.FullName)) {
        if ($line.Length -lt 67) { continue }
        $path = $line.Substring(66).Trim()
        if (-not [IO.Path]::IsPathRooted($path)) { $path = "$($m.DirectoryName)\$path" }
        Stop-If ((Get-Sha $path) -ne $line.Substring(0, 64)) "$path differs from its manifest"
        $frozen++
    }
}
function Get-Neighbours {
    $all = foreach ($d in Get-ChildItem -Directory "$pkg\..\holo", "$pkg\..\act_law*", "$pkg\..\attn-law-a001", "$pkg\..\bnd_law", "$pkg\..\xbar_law*", "$pkg\..\docalc_law", "$pkg\..\credit_law", "$pkg\..\homeo_law") {
        if ($d.Parent.Name -eq 'holo' -and $d.Name -ne 'holo') { continue }
        foreach ($f in Get-ChildItem -File -Recurse -LiteralPath $d.FullName | Where-Object { $_.FullName -notmatch '__pycache__' } | Sort-Object FullName) { "$(Get-Sha $f.FullName) $($f.FullName)" }
    }
    $sum = [Security.Cryptography.SHA256]::Create().ComputeHash($utf8.GetBytes($all -join "`n"))
    @{ files = @($all).Count; sha256 = [BitConverter]::ToString($sum).Replace('-', '').ToLower() }
}
$before = Get-Neighbours
Write-Host "NEIGHBOUR_FILES_MATCHING_THEIR_MANIFESTS=$frozen HASHED=$($before.files)"

Write-Host "=== 2. BUILD AND TESTS ==="
$build = Start-Step "build" $odin (@("build", "$pkg\cli") + $flags + "-out:$exe")
$tests = Start-Step "tests" $odin (@("test", "$pkg\tests") + $flags + "-out:$out\tests.exe")
$null = Wait-Step $build
$testsText = Wait-Step $tests
Stop-If ($testsText -notmatch 'Finished (\d+) tests in' -or $testsText -notmatch 'All tests were successful' -or $testsText -match 'leak|bad free') "tests"
$testCount = [int][regex]::Match($testsText, 'Finished (\d+) tests').Groups[1].Value

Write-Host "=== 3. GATES TWICE, SNAPSHOT DAMAGE, CHECKER ==="
$run1 = Start-Step "run1" $exe @("$out\run1")
$run2 = Start-Step "run2" $exe @("$out\run2")
$gatesText = Wait-Step $run1
$null = Wait-Step $run2
foreach ($file in "holo_law_run_raw.json", "holo_law_snapshot.bin") { Stop-If ((Get-Sha "$out\run1\$file") -ne (Get-Sha "$out\run2\$file")) "the two runs differ in $file" }
Write-Host "RUNS_BYTE_IDENTICAL=true"
$flipText = Wait-Step (Start-Step "flip" $exe @("$out\run1", "--byte-flip")) 4
$sweep = Start-Step "sweep" $exe @("$out\run1", "--tamper-sweep")
$checker = Start-Step "checker" "python" @("-I", "-B", "$pkg\oracles\verify_holo_law.py", "$out\run1")
$sweepText = Wait-Step $sweep
$checkText = Wait-Step $checker
Stop-If ($sweepText -notmatch 'MISSED=0 ' -or $checkText -notmatch 'MISMATCHES=0$') "sweep or checker"

Write-Host "=== 4. TIMING ==="
$timingText = ""
for ($again = 0; $again -lt 3; $again++) {
    $timingText = Wait-Step (Start-Step "timing" $exe @("$out\timing", "--timing"))
    if ($timingText -notmatch 'QUIET_HOST_BLOCKED') { break }
}

# Everything the specification asks for ends here. What follows is the builder's own attempt to break it.
$asked = [ordered]@{ cpu_seconds = [math]::Round([Job]::CpuSeconds(), 1); wall_seconds = [math]::Round(((Get-Date) - $began).TotalSeconds) }
Write-Host "ASKED_PART CPU_SECONDS=$($asked.cpu_seconds) WALL_SECONDS=$($asked.wall_seconds)"

Write-Host "=== 5. THE REFERENCE ON THE SAME NETS, AND PLANTED FAULTS ==="
$versus = Start-Step "versus" "python" @("-I", "-B", "$pkg\trials\versus_crucible.py", "$out\run1", "$out\versus")
$versusText = Wait-Step $versus
Stop-If ($versusText -notmatch 'SWEEP_CELLS_EQUAL_TO_REFERENCE=351/351') "the sweep differs from the reference"
if ($SkipFaults) { Write-Host "NOT SEALED: the planted faults were left out"; exit 0 }
$faultText = Wait-Step (Start-Step "faults" "python" @("-I", "-B", "$pkg\trials\mutants.py", "$out\mutants", $odin))
$after = Get-Neighbours
Stop-If ($after.sha256 -ne $before.sha256) "a neighbour changed while this ran"

Write-Host "=== 6. RECEIPT AND MANIFEST ==="
$cpu = [math]::Round([Job]::CpuSeconds(), 1)
$peak = [Job]::PeakProcessBytes()
$wall = [math]::Round(((Get-Date) - $began).TotalSeconds)
New-Item -ItemType Directory -Force -Path "$pkg\receipts" | Out-Null
Copy-Item "$out\run1\holo_law_run_raw.json", "$out\run1\holo_law_snapshot.bin", "$out\timing\timing.json" "$pkg\receipts\" -Force
[IO.File]::WriteAllText("$pkg\receipts\versus-reference.txt", ($versusText -replace "`r`n", "`n") + "`n", $utf8)
$run = [IO.File]::ReadAllText("$out\run1\holo_law_run_raw.json") | ConvertFrom-Json
$timing = [IO.File]::ReadAllText("$out\timing\timing.json") | ConvertFrom-Json
$receipt = [ordered]@{
    package = "holo-law-a001"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "Owner, 2026-12-25: Owner GO for holo-law-a001"; compiler = (& $odin version | Out-String).Trim(); build_flags = "$($flags -join ' '), bounds checks on"
    binary_sha256 = Get-Sha $exe; hygiene = $hits; hygiene_files = $scanned; neighbour_files_matching_manifests = $frozen; neighbour_files_same_before_and_after = $after.files; neighbours_sha256 = $after.sha256; tests_passed = $testCount
    gates_failed = $run.gates_failed; checks = $run.checks; records = $run.records; chain_head = $run.chain_head
    runs_byte_identical = $true; run_sha256 = Get-Sha "$out\run1\holo_law_run_raw.json"; snapshot_sha256 = Get-Sha "$out\run1\holo_law_snapshot.bin"
    gates = @($gatesText -split "`r?`n"); byte_flip = "$flipText (exit 4)"; tamper_sweep = $sweepText; checker = $checkText
    versus_reference = @($versusText -split "`r?`n"); planted_faults = @($faultText -split "`r?`n")
    timing = $timing; cpu_counted_by_job_object = $counted; asked_part = $asked; with_attack_and_faults = [ordered]@{ cpu_seconds = $cpu; wall_seconds = $wall }
    peak_resident_mib = $rss; largest_process_peak_commit_bytes = $peak
    within_budget = [ordered]@{ cpu_300_asked_part = ($asked.cpu_seconds -le 300); cpu_300_everything = ($cpu -le 300); wall_600 = ($wall -le 600); memory_512mib_own_programs = (($rss["run1"], $rss["sweep"], $rss["checker"], $rss["timing"], $rss["versus"] | Measure-Object -Maximum).Maximum -le 512); memory_512mib_compiler = (($rss["build"], $rss["tests"] | Measure-Object -Maximum).Maximum -le 512) }
}
[IO.File]::WriteAllText("$pkg\HOLO-LAW-A001-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n", $utf8)
$skip = "HOLO-LAW-A001-MANIFEST.sha256", "WORKBENCH-RECEIPT-HOLO-LAW.json"
$lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.Name -notin $skip } | ForEach-Object { "$(Get-Sha $_.FullName)  $($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
[IO.File]::WriteAllText("$pkg\HOLO-LAW-A001-MANIFEST.sha256", ($lines -join "`n") + "`n", $utf8)
$bad = @([IO.File]::ReadAllLines("$pkg\HOLO-LAW-A001-MANIFEST.sha256") | Where-Object { (Get-Sha "$pkg\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
Stop-If ($bad -ne 0) "$bad files do not match the manifest"
Write-Host "MANIFEST_FILES=$(@($lines).Count) MISMATCHES=0 CPU_SECONDS=$cpu WALL_SECONDS=$wall PEAK_PROCESS_MIB=$([math]::Round($peak / 1MB)) COUNTED=$counted"
Write-Host "PEAK_RESIDENT_MIB $(($rss.Keys | ForEach-Object { "$_=$($rss[$_])" }) -join ' ')"
Write-Host "HOLO_LAW_BUILD_AND_VERIFY_COMPLETE=true"
