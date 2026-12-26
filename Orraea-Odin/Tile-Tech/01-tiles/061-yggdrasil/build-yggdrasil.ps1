# Builds and checks yggdrasil-a001: hygiene, tests, timing, the gates twice, tamper checks, the independent oracle, and
# the mutations. Then writes the receipt and the manifest. Stops with a nonzero code at the first failure.
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\yggdrasil"
$flags = "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
$began = Get-Date
$script:peakTile = 0
$script:peakAny = 0
New-Item -ItemType Directory -Force -Path $out | Out-Null

# This process joins a job object, and so does everything it starts. The job adds up the CPU time of all of them,
# compilers and workers included.
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class YggJob {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr a, string n);
    [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr j, IntPtr p);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern bool QueryInformationJobObject(IntPtr j, int c, long[] i, int n, IntPtr r);
    static IntPtr job;
    public static bool Join() { job = CreateJobObject(IntPtr.Zero, null); return AssignProcessToJobObject(job, GetCurrentProcess()); }
    public static double CpuSeconds() { var v = new long[6]; return QueryInformationJobObject(job, 1, v, 48, IntPtr.Zero) ? (v[0] + v[1]) / 1e7 : -1; }
}
'@
$jobOk = [YggJob]::Join()

function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Stop-If([bool]$bad, [string]$why, [int]$code) { if ($bad) { Write-Host "FAILED: $why"; exit $code } }
function Get-Cpu { [math]::Round((Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples 2 | ForEach-Object { $_.CounterSamples[0].CookedValue } | Measure-Object -Average).Average, 1) }
# Starts a program with its output in a file. Wait-Step waits, shows the output and keeps the peak memory.
function Start-Step([string]$name, [string]$file, [string[]]$arguments) {
    $quoted = $arguments | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } }
    $p = Start-Process -FilePath $file -ArgumentList $quoted -NoNewWindow -PassThru -RedirectStandardOutput "$out\$name.txt" -RedirectStandardError "$out\$name.err.txt"
    $null = $p.Handle # keeps the exit code readable
    @{ name = $name; p = $p; tile = ($file -eq $exe) }
}
function Wait-Step($step, [int]$want = 0) {
    while (-not $step.p.WaitForExit(20)) {
        try { $m = $step.p.PeakWorkingSet64 } catch { $m = 0 }
        $script:peakAny = [math]::Max($script:peakAny, $m)
        if ($step.tile) { $script:peakTile = [math]::Max($script:peakTile, $m) }
    }
    $text = ([IO.File]::ReadAllText("$out\$($step.name).txt") + [IO.File]::ReadAllText("$out\$($step.name).err.txt")).Trim()
    if ($text) { Write-Host $text }
    Stop-If ($step.p.ExitCode -ne $want) "$($step.name) ended with $($step.p.ExitCode), not $want" 1
    $text
}

Write-Host "=== 0. HYGIENE ==="
$hits = 0
$scanned = 0
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\cold\*.odin", "$pkg\cli\*.odin", "$pkg\gates\*.odin") {
    $scanned++
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        if ($line -match '^import .*"([^"]+)"' -and $matches[1] -notmatch '^(core:|\.\./(src|cold|gates)$)') { Write-Host "IMPORT $($f.Name):${n}: $line"; $hits++ }
        $code = ($line -replace '"(\\.|[^"\\])*"', '""') -replace '//.*$', ''
        if ($code -match '\b(f16|f32|f64|float|do)\b|(?<![\w.])\d[\d_]*\.\d|(?<![\w.])\d[\d_]*[eE][+-]?\d') { Write-Host "HIT $($f.Name):${n}: $line"; $hits++ }
        if ($f.Directory.Name -eq 'src' -and $code -match '[/%]') { Write-Host "DIVISION $($f.Name):${n}: $line"; $hits++ }
    }
}
Stop-If ($hits -ne 0) "$hits lines use a float, 'do', a foreign package, or a division in src" 2
Write-Host "HYGIENE_FILES=$scanned HYGIENE_HITS=0"

Write-Host "=== 1. TESTS AND BUILD ==="
$exe = "$out\yggdrasil.exe"
$steps = @((Start-Step "test_src" "odin" (@("test", "$pkg\src") + $flags + "-out:$out\src_test.exe")),
    (Start-Step "test_cold" "odin" (@("test", "$pkg\cold") + $flags + "-out:$out\cold_test.exe")),
    (Start-Step "build" "odin" (@("build", "$pkg\cli", "-o:speed", "-microarch:native") + $flags + "-out:$exe")))
foreach ($s in $steps) { $null = Wait-Step $s }

Write-Host "=== 2. TIMING ==="
$before = Get-Cpu
for ($wait = 0; $before -gt 15 -and $wait -lt 10; $wait++) { $before = Get-Cpu } # up to 20 s for a quiet moment, then measured once
foreach ($i in 1, 2, 3) { $null = Wait-Step (Start-Step "timing_$i" $exe @("--out-dir", "$out\timing_$i", "--timing")) }
$after = Get-Cpu
$quiet = if ([math]::Max($before, $after) -le 15) { "QUIET_HOST" } else { "QUIET_HOST_BLOCKED" }
Write-Host "$quiet cpu_before=$before% cpu_after=$after%"

Write-Host "=== 3. GATES TWICE, LIMITS, TAMPER CHECKS ==="
$steps = @((Start-Step "run1" $exe @("--out-dir", "$out\run1")), (Start-Step "run2" $exe @("--out-dir", "$out\run2")),
    (Start-Step "limits" $exe @("--out-dir", "$out\limits", "--limits")), (Start-Step "sweep" $exe @("--out-dir", "$out\sweep", "--tamper-sweep")))
$null = Wait-Step (Start-Step "flip" $exe @("--out-dir", "$out\flip", "--byte-flip")) 4
$text = foreach ($s in $steps) { Wait-Step $s }
$gatesText, $sweepText = $text[0], $text[3]
foreach ($f in "yggdrasil_run_raw.json", "yggdrasil.chronicle") { Stop-If ((Get-Sha "$out\run1\$f") -ne (Get-Sha "$out\run2\$f")) "the two runs differ in $f" 1 }
Write-Host "RUNS_BYTE_IDENTICAL=true"

Write-Host "=== 4. INDEPENDENT ORACLE AND MUTATIONS ==="
$check = Start-Step "oracle" "python" @("-I", "-B", "$pkg\oracles\verify_yggdrasil.py", "$out\run1", "$out\run2")
$mutate = Start-Step "mutations" "python" @("-I", "-B", "$pkg\trials\mutations.py", "$out\mutations")
$oracle = Wait-Step $check
$mutations = Wait-Step $mutate

Write-Host "=== 5. RECEIPT AND MANIFEST ==="
$utf8 = New-Object Text.UTF8Encoding $false
$run = [IO.File]::ReadAllText("$out\run1\yggdrasil_run_raw.json") | ConvertFrom-Json
$timing = [ordered]@{ host = $quiet; cpu_before_percent = $before; cpu_after_percent = $after; note = "median of three rounds, picoseconds per operation" }
$rounds = foreach ($i in 1, 2, 3) { [IO.File]::ReadAllText("$out\timing_$i\yggdrasil_timing.json") | ConvertFrom-Json }
foreach ($t in $rounds) { Stop-If (-not $t.hierarchy_stood) "the timed hierarchy was given up" 1 }
foreach ($o in $rounds[0].PSObject.Properties.Name | Where-Object { $_ -cmatch '^[A-Z]' }) {
    $timing[$o] = [ordered]@{ p50_ps = (@($rounds.$o.p50_ps) | Sort-Object)[1]; p95_ps = (@($rounds.$o.p95_ps) | Sort-Object)[1] }
}
$counts = [ordered]@{}
foreach ($p in $run.PSObject.Properties) { if ($p.Name -notmatch '^(package|receipts|zoom|yg_g\d)$') { $counts[$p.Name] = $p.Value } }
$gates = [ordered]@{}
foreach ($g in 0..6) { $gates["YG-G$g"] = if ($run."yg_g$g") { "PASS" } else { "FAIL" } }
$gates["YG-G7"] = if ($quiet -eq 'QUIET_HOST') { 'PASS' } else { 'PASS_WITH_QUIET_HOST_BLOCKED' }
$cpu = [math]::Round([YggJob]::CpuSeconds(), 1)
$wall = [math]::Round(((Get-Date) - $began).TotalSeconds, 1)
$tileMb = [math]::Round($script:peakTile / 1MB, 1)
$anyMb = [math]::Round($script:peakAny / 1MB, 1)
Stop-If (-not $jobOk -or $cpu -lt 0) "CPU time could not be measured" 1
Stop-If ($cpu -gt 300 -or $wall -gt 600 -or $anyMb -gt 512) "over the resource limit: $cpu CPU s, $wall s, $anyMb MiB" 1
Copy-Item "$out\limits\yggdrasil_limits.json" "$pkg\LIMITS.json"
$receipt = [ordered]@{
    package = "yggdrasil-a001"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "owner GO for yggdrasil-a001, 2026-12-23: end to end, repair, rescue and hillclimb permitted"
    compiler = (& odin version | Out-String).Trim(); build_flags = "-o:speed -microarch:native $($flags -join ' '), bounds checks on"
    gates = $gates; runs_byte_identical = $true
    run_json_sha256 = Get-Sha "$out\run1\yggdrasil_run_raw.json"; snapshot_sha256 = Get-Sha "$out\run1\yggdrasil.chronicle"
    gates_line = $gatesText; tamper_sweep = $sweepText; byte_flip_exit = 4
    oracle = @($oracle -split "`r?`n"); mutations = @($mutations -split "`r?`n")
    counts = $counts; zoom = $run.zoom; timing = $timing
    resources = [ordered]@{ cpu_seconds = $cpu; wall_seconds = $wall; peak_working_set_mib_tile = $tileMb; peak_working_set_mib_any_direct_process = $anyMb
        note = "cpu covers this script and everything it started; memory is sampled for directly started processes only" }
}
[IO.File]::WriteAllText("$pkg\YGGDRASIL-A001-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 5) -replace "`r`n", "`n") + "`n", $utf8)
$manifest = "$pkg\YGGDRASIL-A001-MANIFEST.sha256"
# the Library's answer is written after sealing, so it is not part of the seal
$lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.FullName -ne $manifest -and $_.Name -ne 'WORKBENCH-RECEIPT-YGGDRASIL.json' } |
    ForEach-Object { "$(Get-Sha $_.FullName) *$($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
[IO.File]::WriteAllText($manifest, ($lines -join "`n") + "`n", $utf8)
$bad = @([IO.File]::ReadAllLines($manifest) | Where-Object { (Get-Sha "$pkg\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
Stop-If ($bad -ne 0) "$bad files do not match the manifest" 1
Write-Host "MANIFEST_FILES=$($lines.Count) MISMATCHES=0"
Write-Host "RESOURCES cpu=${cpu}s wall=${wall}s peak_tile=${tileMb}MiB peak_any=${anyMb}MiB"
Write-Host "YGGDRASIL_A001_BUILD_AND_VERIFY_COMPLETE=true"
