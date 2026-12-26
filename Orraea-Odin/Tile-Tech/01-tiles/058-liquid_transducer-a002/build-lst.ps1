# Builds and checks LST-a002: every lst-a001 charter gate (LST-G0..LST-G6) and the lst-a002 repairs. Stops with a nonzero code at the first failure.
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$lab = Split-Path $pkg -Parent
$out = "C:\orraea-odin-target\liquid_transducer-a002"
$pins = [ordered]@{
    "chronocyte\src\chr_bitslice.odin" = "f97a8193e682afed648c38e713e84c163e6c12c83faf28af37f28c9c8a258e36"
    "chronocyte\src\chr_types.odin"    = "8ae6f0f56b86d86bf88cb326eaf06681630be24167f65558afedefb25cf42427"
    "paladin\src\lattice.odin"         = "2ee07aaddc1c23414a7040cf80cf7848533fb7bd30969ba3518ef25fbf446589"
    "liquid_transducer\LST-A001-MANIFEST.sha256" = "938d64999df44c3337431a3ad7e0e2a69e61522ec529cd7946e5ffa3ca906b03"
}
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
    # the parent is sealed: every file its manifest lists must still be the same
    foreach ($line in [IO.File]::ReadAllLines("$lab\liquid_transducer\LST-A001-MANIFEST.sha256")) {
        Stop-If ((Get-Sha "$lab\liquid_transducer\$($line.Substring(66))") -ne $line.Substring(0, 64)) "lst-a001 changed: $($line.Substring(66)) ($when)" 2
    }
    Write-Host "SIBLING_PINS=OK PARENT_A001_UNCHANGED=true $when"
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
$hits = 0
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\gates\*.odin", "$pkg\cold\*.odin", "$pkg\cli\*.odin") {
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
$exe = "$out\lst_a002.exe"
$steps = @(
    (Start-Step "test_src" "odin" (@("test", "$pkg\src") + $flags + "-out:$out\lst_src_test.exe")),
    (Start-Step "test_gates" "odin" (@("test", "$pkg\gates", "-o:speed") + $flags + "-out:$out\lst_gates_test.exe")),
    (Start-Step "build" "odin" (@("build", "$pkg\cli", "-o:speed", "-microarch:native") + $flags + "-out:$exe"))
)
foreach ($s in $steps) { $null = Wait-Step $s }

Write-Host "=== 2. TIMING ==="
$before = Get-Cpu
for ($wait = 0; $before -gt 15 -and $wait -lt 10; $wait++) { $before = Get-Cpu } # up to 20 s for a quiet moment, then measured once
$null = Wait-Step (Start-Step "timing" $exe @("--out-dir", $out, "--timing"))
$after = Get-Cpu
$quiet = if ([math]::Max($before, $after) -le 15) { "QUIET_HOST" } else { "QUIET_HOST_BLOCKED" }
Write-Host "$quiet cpu_before=$before% cpu_after=$after%"

Write-Host "=== 3. GATES, TWICE ==="
$steps = foreach ($r in "run1", "run2") { Start-Step $r $exe @("--out-dir", "$out\$r") }
foreach ($s in $steps) { $null = Wait-Step $s }
Stop-If ((Get-Sha "$out\run1\lst_run_raw.json") -ne (Get-Sha "$out\run2\lst_run_raw.json")) "the two runs differ" 1
Write-Host "RUNS_BYTE_IDENTICAL=true"

Write-Host "=== 4. TAMPER CHECKS AND INDEPENDENT ORACLE ==="
$flip = Start-Step "flip" $exe @("--out-dir", $out, "--byte-flip")
$sweep = Start-Step "sweep" $exe @("--out-dir", $out, "--tamper-sweep")
$check = Start-Step "oracle" "python" @("-I", "-B", "$pkg\oracles\verify_lst.py", "$out\run1\lst_run_raw.json", "$out\run2\lst_run_raw.json")
$null = Wait-Step $flip 4
$oracle = Wait-Step $check
$compare = Wait-Step (Start-Step "compare" "python" @("-I", "-B", "$pkg\oracles\compare_a001.py"))
$sweepText = Wait-Step $sweep
Test-Pins "after"

Write-Host "=== 5. RECEIPT AND MANIFEST ==="
$utf8 = New-Object Text.UTF8Encoding $false
$run = [IO.File]::ReadAllText("$out\run1\lst_run_raw.json") | ConvertFrom-Json
$t = [IO.File]::ReadAllText("$out\lst_timing.json") | ConvertFrom-Json
Stop-If (-not ($t.crystal_stayed_frozen -and $t.liquid_stayed_unfrozen)) "a timed cell left its phase" 1
$timing = [ordered]@{ host = $quiet; cpu_before_percent = $before; cpu_after_percent = $after }
foreach ($o in "CRYSTAL_TICK", "COMPLEX_LIQUID", "PALADIN_E8_ARMOR", "CHRONOCYTE_ROBDD64", "LIQUID_TICK") { $timing[$o] = [ordered]@{ p50_ps = $t.$o.p50_ps; p95_ps = $t.$o.p95_ps } }
$counts = [ordered]@{}
foreach ($p in $run.PSObject.Properties) { if ($p.Name -match '^(ls1|esp|e8|robdd|protocol|latch|ls7|sweep|wake|drift|warm|leaks|bad|restart|softened|envelope|recall|noisy|change1)') { $counts[$p.Name] = $p.Value } }
$wall = [math]::Round(((Get-Date) - $began).TotalSeconds, 1)
$cpuTotal = [math]::Round($script:cpu, 1)
$peakMb = [math]::Round($script:peak / 1MB, 1)
Stop-If ($cpuTotal -gt 300 -or $wall -gt 600 -or $peakMb -gt 512) "over the resource limit: $cpuTotal CPU s, $wall s, $peakMb MiB" 1
$receipt = [ordered]@{
    package = "lst-a002"; parent = "lst-a001"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "owner-go-lst-a001-liquid-transducer-v01 sha256 96eff0c3f2507096602b74adc80be6e5b673bd1d18e8c42cd46bc085e920e6e7"
    origin = "lst-a001 plus the repairs asked for in the owner's line-by-line review; see README.md for what was adopted, changed or declined"
    gates = [ordered]@{ "LST-G0" = "PASS"; "LST-G1" = "PASS"; "LST-G2" = "PASS"; "LST-G3" = "PASS"; "LST-G4" = "PASS"; "LST-G5" = "PASS"; "A002-REPAIRS" = "PASS"; "LST-G6" = "$(if ($quiet -eq 'QUIET_HOST') { 'PASS' } else { 'PASS_WITH_QUIET_HOST_BLOCKED' })" }
    run_json_sha256 = Get-Sha "$out\run1\lst_run_raw.json"
    runs_byte_identical = $true; matched_comparison = @($compare -split "`r?`n"); oracle = @($oracle -split "`r?`n"); tamper_sweep = "$sweepText"
    sibling_sha256 = $pins; counts = $counts; timing = $timing
    resources = [ordered]@{ cpu_seconds = $cpuTotal; wall_seconds = $wall; peak_working_set_mib = $peakMb; note = "directly started processes; child compilers and oracle workers are not included" }
}
[IO.File]::WriteAllText("$pkg\LST-A002-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 5) -replace "`r`n", "`n") + "`n", $utf8)
$manifest = "$pkg\LST-A002-MANIFEST.sha256"
$lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.FullName -ne $manifest } |
    ForEach-Object { "$(Get-Sha $_.FullName) *$($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
[IO.File]::WriteAllText($manifest, ($lines -join "`n") + "`n", $utf8)
$bad = @([IO.File]::ReadAllLines($manifest) | Where-Object { (Get-Sha "$pkg\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
Stop-If ($bad -ne 0) "$bad files do not match the manifest" 1
Write-Host "MANIFEST_FILES=$($lines.Count) MISMATCHES=0"
Write-Host "RESOURCES cpu=${cpuTotal}s wall=${wall}s peak=${peakMb}MiB"
Write-Host "LST_A002_BUILD_AND_VERIFY_COMPLETE=true"
