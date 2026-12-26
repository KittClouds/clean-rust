# Builds and checks LST-a003: every gate of lst-a001 and lst-a002, the held-out six-arm experiment, and the ablations. Stops with a nonzero code at the first failure.
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$lab = Split-Path $pkg -Parent
$out = "C:\orraea-odin-target\liquid_transducer-a003"
$pins = [ordered]@{
    "chronocyte\src\chr_bitslice.odin" = "f97a8193e682afed648c38e713e84c163e6c12c83faf28af37f28c9c8a258e36"
    "chronocyte\src\chr_types.odin"    = "8ae6f0f56b86d86bf88cb326eaf06681630be24167f65558afedefb25cf42427"
    "paladin\src\lattice.odin"         = "2ee07aaddc1c23414a7040cf80cf7848533fb7bd30969ba3518ef25fbf446589"
    "liquid_transducer\LST-A001-MANIFEST.sha256"      = "938d64999df44c3337431a3ad7e0e2a69e61522ec529cd7946e5ffa3ca906b03"
    "liquid_transducer-a002\LST-A002-MANIFEST.sha256" = "3eeaea6477a01e6bf5369568e87ba1d09bb8013b76fa144ae57b250ad1069e97"
}
$parents = [ordered]@{ "a001" = "liquid_transducer\LST-A001-MANIFEST.sha256"; "a002" = "liquid_transducer-a002\LST-A002-MANIFEST.sha256" }
$flags = "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors", "-collection:kitsune=$lab\kitsune-fst\src"
$began = Get-Date
$script:cpu = 0.0
$script:peak = 0
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Stop-If([bool]$bad, [string]$why, [int]$code) { if ($bad) { Write-Host "FAILED: $why"; exit $code } }
function Get-Cpu { [math]::Round((Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples 2 | ForEach-Object { $_.CounterSamples[0].CookedValue } | Measure-Object -Average).Average, 1) }
function Test-Pins([string]$when) {
    foreach ($p in $pins.Keys) { Stop-If ((Get-Sha "$lab\$p") -ne $pins[$p]) "$p is not the pinned file ($when)" 2 }
    # lst-a001 and lst-a002 are sealed: every file their manifests list must still be the same
    $n = 0
    foreach ($m in $parents.Values) {
        $folder = Split-Path "$lab\$m" -Parent
        foreach ($line in [IO.File]::ReadAllLines("$lab\$m")) {
            Stop-If ((Get-Sha "$folder\$($line.Substring(66))") -ne $line.Substring(0, 64)) "sealed file changed: $folder $($line.Substring(66)) ($when)" 2
            $n++
        }
    }
    Write-Host "SIBLING_PINS=OK SEALED_FILES_UNCHANGED=$n $when"
}
# Starts a program with its output in a file. Wait-Step waits, shows the output, and adds up CPU and peak memory.
function Start-Step([string]$name, [string]$file, [string[]]$arguments) {
    $quoted = $arguments | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } }
    $p = Start-Process -FilePath $file -ArgumentList $quoted -NoNewWindow -PassThru -RedirectStandardOutput "$out\$name.txt" -RedirectStandardError "$out\$name.err.txt"
    $null = $p.Handle # keeps the exit code readable
    @{ name = $name; p = $p }
}
function Wait-Step($step, [int]$want = 0) {
    while (-not $step.p.WaitForExit(50)) { try { $script:peak = [math]::Max($script:peak, $step.p.PeakWorkingSet64) } catch {} }
    $script:cpu += $step.p.TotalProcessorTime.TotalSeconds
    $text = ([IO.File]::ReadAllText("$out\$($step.name).txt") + [IO.File]::ReadAllText("$out\$($step.name).err.txt")).Trim()
    if ($text) { Write-Host $text }
    Stop-If ($step.p.ExitCode -ne $want) "$($step.name) ended with $($step.p.ExitCode), not $want" 1
    $text
}

Write-Host "=== 0. CUSTODY AND HYGIENE ==="
Test-Pins "before"
# the control arms are the sealed sources, apart from the package name and the import depth
foreach ($v in $parents.Keys) {
    $folder = Split-Path "$lab\$($parents[$v])" -Parent
    foreach ($f in "lst_types", "lst_reservoir", "lst_viscosity") {
        $want = [IO.File]::ReadAllText("$folder\src\$f.odin").Replace("package liquid_transducer", "package lst_$v").Replace('"../../', '"../../../')
        Stop-If ([IO.File]::ReadAllText("$pkg\controls\$v\$f.odin") -cne $want) "controls\$v\$f.odin is not the sealed source" 2
    }
}
Write-Host "CONTROLS_ARE_SEALED_SOURCES=true"
$hits = 0
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\gates\*.odin", "$pkg\cold\*.odin", "$pkg\cli\*.odin", "$pkg\experiment\*.odin", "$pkg\controls\*\*.odin") {
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        $code = $line -replace '//.*$', ''
        if ($code -match '\b(f16|f32|f64|float)\b|\bdo\b|\bbright_eye\b|\bocellus_abi_v2\b|\s/=?\s|\s%%?=?\s') { Write-Host "HIT $($f.Name):${n}: $line"; $hits++ }
    }
}
Stop-If ($hits -ne 0) "$hits lines use a float, a division, 'do' or a forbidden package" 2
Write-Host "HYGIENE_HITS=0"

Write-Host "=== 1. TESTS AND BUILD ==="
$exe = "$out\lst_a003.exe"
function Build-Test([string]$name) { Start-Step "test_$name" "odin" (@("test", "$pkg\$name", "-o:speed") + $flags + "-out:$out\lst_${name}_test.exe") }
# a few compilers at a time: each needs about 1 GB
foreach ($s in @((Build-Test "src"), (Build-Test "gates"))) { $null = Wait-Step $s }
$steps = @((Build-Test "experiment"), (Start-Step "build" "odin" (@("build", "$pkg\cli", "-o:speed", "-microarch:native") + $flags + "-out:$exe")),
    (Start-Step "build_a002" "odin" (@("build", "$lab\liquid_transducer-a002\cli", "-o:speed", "-microarch:native") + $flags + "-out:$out\lst_a002.exe")))
foreach ($s in $steps) { $null = Wait-Step $s }

Write-Host "=== 2. TIMING ==="
$before = Get-Cpu
for ($wait = 0; $before -gt 15 -and $wait -lt 10; $wait++) { $before = Get-Cpu } # up to 20 s for a quiet moment, then measured once
# the sealed lst-a002 program and this one, turn about, on the same host. The median of the three rounds is reported.
foreach ($i in 1, 2, 3) { foreach ($v in "a002", "a003") { $null = Wait-Step (Start-Step "timing_${v}_$i" "$out\lst_$v.exe" @("--out-dir", "$out\timing_${v}_$i", "--timing")) } }
$after = Get-Cpu
$quiet = if ([math]::Max($before, $after) -le 15) { "QUIET_HOST" } else { "QUIET_HOST_BLOCKED" }
Write-Host "$quiet cpu_before=$before% cpu_after=$after%"

Write-Host "=== 3. GATES, TWICE ==="
$steps = foreach ($r in "run1", "run2") { Start-Step $r $exe @("--out-dir", "$out\$r") }
foreach ($s in $steps) { $null = Wait-Step $s }
Stop-If ((Get-Sha "$out\run1\lst_run_raw.json") -ne (Get-Sha "$out\run2\lst_run_raw.json")) "the two runs differ" 1
Write-Host "RUNS_BYTE_IDENTICAL=true"

Write-Host "=== 4. HELD-OUT EXPERIMENT, TWICE ==="
$streams = 400
$steps = foreach ($r in "run1", "run2") { foreach ($n in 0, 5, 10, 20) { Start-Step "${r}_streams_$n" $exe @("--out-dir", "$out\$r", "--experiment", "$n", "20001", "$streams") } }
foreach ($s in $steps) { $null = Wait-Step $s }
$hashes = [ordered]@{}
foreach ($n in 0, 5, 10, 20) {
    $hashes["streams_$n.csv"] = Get-Sha "$out\run1\streams_$n.csv"
    Stop-If ($hashes["streams_$n.csv"] -ne (Get-Sha "$out\run2\streams_$n.csv")) "the two experiment runs differ at $n% noise" 1
}
Write-Host "EXPERIMENT_RUNS_BYTE_IDENTICAL=true"
$summary = Wait-Step (Start-Step "summary" "python" @("-B", "$pkg\experiment\summarise.py", "$out\run1", "$pkg\RESULTS-TABLES.md"))

Write-Host "=== 5. TAMPER CHECKS, INDEPENDENT ORACLE, ABLATIONS ==="
$flip = Start-Step "flip" $exe @("--out-dir", $out, "--byte-flip")
$sweep = Start-Step "sweep" $exe @("--out-dir", $out, "--tamper-sweep")
$foreign = Start-Step "foreign" $exe @("--out-dir", $out, "--load-cold", "$pkg\fixtures\lst-a002-cold", "15")
$check = Start-Step "oracle" "python" @("-I", "-B", "$pkg\oracles\verify_lst.py", "$out\run1\lst_run_raw.json", "$out\run2\lst_run_raw.json")
$ablate = Start-Step "ablations" "python" @("-I", "-B", "$pkg\trials\ablations.py", "$out\ablations")
$null = Wait-Step $flip 4
$foreignText = Wait-Step $foreign
Stop-If ($foreignText -ne "COLD_H_FOREIGN_JOURNAL receipts=15 rules_restored=4 dropped=0") "the lst-a002 store did not load as expected" 1
$oracle = Wait-Step $check
$streamOracle = Wait-Step (Start-Step "stream_oracle" "python" @("-I", "-B", "$pkg\oracles\verify_lst.py", "--streams", "$out\run1", "16"))
$ablations = Wait-Step $ablate
$sweepText = Wait-Step $sweep
Test-Pins "after"

Write-Host "=== 6. RECEIPT AND MANIFEST ==="
$utf8 = New-Object Text.UTF8Encoding $false
$run = [IO.File]::ReadAllText("$out\run1\lst_run_raw.json") | ConvertFrom-Json
$timing = [ordered]@{ host = $quiet; cpu_before_percent = $before; cpu_after_percent = $after }
foreach ($v in "a002", "a003") {
    $rounds = foreach ($i in 1, 2, 3) { [IO.File]::ReadAllText("$out\timing_${v}_$i\lst_timing.json") | ConvertFrom-Json }
    foreach ($t in $rounds) { Stop-If (-not ($t.crystal_stayed_frozen -and $t.liquid_stayed_unfrozen)) "a timed cell left its phase" 1 }
    $timing[$v] = [ordered]@{}
    foreach ($o in $rounds[0].PSObject.Properties.Name | Where-Object { $_ -cmatch '^[A-Z]' }) {
        $timing[$v][$o] = [ordered]@{ p50_ps = (@($rounds.$o.p50_ps) | Sort-Object)[1]; p95_ps = (@($rounds.$o.p95_ps) | Sort-Object)[1] }
    }
}
$counts = [ordered]@{}
foreach ($p in $run.PSObject.Properties) { if ($p.Name -match '^(ls1|esp|e8|robdd|protocol|latch|ls7|sweep|wake|drift|warm|leaks|bad|restart|softened|envelope|recall|noisy|change1)') { $counts[$p.Name] = $p.Value } }
$wall = [math]::Round(((Get-Date) - $began).TotalSeconds, 1)
$cpuTotal = [math]::Round($script:cpu, 1)
$peakMb = [math]::Round($script:peak / 1MB, 1)
Stop-If ($cpuTotal -gt 300 -or $wall -gt 600 -or $peakMb -gt 512) "over the resource limit: $cpuTotal CPU s, $wall s, $peakMb MiB" 1
$receipt = [ordered]@{
    package = "lst-a003"; parent = "lst-a002"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "owner-go-lst-a001-liquid-transducer-v01 sha256 96eff0c3f2507096602b74adc80be6e5b673bd1d18e8c42cd46bc085e920e6e7"
    origin = "lst-a002 plus selective plasticity, under the owner's GO for LST-a003 CRYOSTASIS; settings were fixed before the held-out seeds were run"
    gates = [ordered]@{ "LST-G0" = "PASS"; "LST-G1" = "PASS"; "LST-G2" = "PASS"; "LST-G3" = "PASS"; "LST-G4" = "PASS"; "LST-G5" = "PASS"; "A002-REPAIRS" = "PASS"; "A003-CONTROLS-ARE-SEALED-SOURCES" = "PASS"; "A003-OFF-EQUALS-A002" = "PASS"; "A003-STREAM-ORACLE" = "PASS"; "A003-ABLATIONS" = "PASS"; "A003-LOADS-A002-COLD-H" = "PASS"; "LST-G6" = "$(if ($quiet -eq 'QUIET_HOST') { 'PASS' } else { 'PASS_WITH_QUIET_HOST_BLOCKED' })" }
    run_json_sha256 = Get-Sha "$out\run1\lst_run_raw.json"
    runs_byte_identical = $true
    experiment = [ordered]@{ seeds = "20001..20400, not used for any setting"; streams_per_scenario_and_noise = $streams; scenarios = 11; noise_percent = @(0, 5, 10, 20); arms = 6; csv_sha256 = $hashes; summary = @($summary -split "`r?`n"); stream_oracle = @($streamOracle -split "`r?`n") }
    ablations = @($ablations -split "`r?`n"); foreign_cold_h = $foreignText; oracle = @($oracle -split "`r?`n"); tamper_sweep = "$sweepText"
    sibling_sha256 = $pins; counts = $counts; timing = $timing
    resources = [ordered]@{ cpu_seconds = $cpuTotal; wall_seconds = $wall; peak_working_set_mib = $peakMb; note = "directly started processes; child compilers and oracle workers are not included" }
}
[IO.File]::WriteAllText("$pkg\LST-A003-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 5) -replace "`r`n", "`n") + "`n", $utf8)
$manifest = "$pkg\LST-A003-MANIFEST.sha256"
$lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.FullName -ne $manifest } |
    ForEach-Object { "$(Get-Sha $_.FullName) *$($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
[IO.File]::WriteAllText($manifest, ($lines -join "`n") + "`n", $utf8)
$bad = @([IO.File]::ReadAllLines($manifest) | Where-Object { (Get-Sha "$pkg\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
Stop-If ($bad -ne 0) "$bad files do not match the manifest" 1
Write-Host "MANIFEST_FILES=$($lines.Count) MISMATCHES=0"
Write-Host "RESOURCES cpu=${cpuTotal}s wall=${wall}s peak=${peakMb}MiB"
Write-Host "LST_A003_BUILD_AND_VERIFY_COMPLETE=true"
