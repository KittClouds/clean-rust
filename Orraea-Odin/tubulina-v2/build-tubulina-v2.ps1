# Builds TUBULINA-v2-a001, runs every gate twice, then the independent check, the damage tests, the timing and the planted
# faults, and writes the receipt and the manifest. Stops at the first broken step.
# build-tubulina-v2.ps1 -VerifyManifest only compares the files with TUBULINA-V2-A001-MANIFEST.sha256.
param([switch]$VerifyManifest)
$ErrorActionPreference = 'Stop'
$pkg = $PSScriptRoot -replace '\\', '/'
$t = 'C:/orraea-odin-target/tubulina-v2'
$utf8 = New-Object Text.UTF8Encoding $false
$manifest = "$pkg/TUBULINA-V2-A001-MANIFEST.sha256"
$flags = '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-warnings-as-errors'

function Need([bool]$ok, [string]$why) { if (-not $ok) { Write-Host "FAILED: $why"; exit 1 } }
function Sha([string]$p) { (Get-FileHash -Algorithm SHA256 -LiteralPath $p).Hash.ToLower() }
function Json([string]$p) { Get-Content -Raw -LiteralPath $p | ConvertFrom-Json }
function Test-Manifest {
  $bad = 0; $n = 0
  foreach ($line in [IO.File]::ReadAllLines($manifest)) {
    $n++; $h, $f = $line -split '  ', 2
    if (-not (Test-Path -LiteralPath "$pkg/$f") -or (Sha "$pkg/$f") -ne $h) { $bad++; Write-Host "MISMATCH $f" }
  }
  Write-Host "MANIFEST files=$n mismatches=$bad"
  return $bad -eq 0 -and $n -gt 0
}
if ($VerifyManifest) { exit $(if (Test-Manifest) { 0 } else { 1 }) }

$clock = [Diagnostics.Stopwatch]::StartNew()
$script:cpu = 0.0
# Processor time covers the started program itself, not programs it starts (for the compiler: the linker).
function Begin-Run([string]$exe, [string[]]$with, [string]$log) {
  $p = Start-Process $exe -ArgumentList $with -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
  $null = $p.Handle
  return $p
}
function End-Run($p) { $p.WaitForExit(); $script:cpu += $p.TotalProcessorTime.TotalSeconds; return $p.ExitCode }

New-Item -ItemType Directory -Force "$t/run1", "$t/run2", "$pkg/receipts" | Out-Null

Write-Host '=== 0. A001, WHICH THIS PACKAGE IMPORTS ==='
$donor = (Resolve-Path "$pkg/../tubulina").Path -replace '\\', '/'
$used = 0
foreach ($line in [IO.File]::ReadAllLines("$donor/TUBULINA-A001-MANIFEST.sha256")) {
  $h, $f = $line -split '  ', 2
  if ($f -match '^(src|cold)/') { $used++; Need ((Sha "$donor/$f") -eq $h) "a001 has changed: $f" }
}
Need ($used -eq (Get-ChildItem -File "$donor/src", "$donor/cold").Count) 'a001 has files that are not in its manifest'
$donorSeal = Sha "$donor/TUBULINA-A001-MANIFEST.sha256"
Write-Host "$used files as sealed"

Write-Host '=== 1. SOURCE HYGIENE ==='
$hits = [ordered]@{ float = 0; do = 0; divide = 0; remainder = 0 }
$scanned = 0
foreach ($d in 'src', 'cli') {
  foreach ($f in Get-ChildItem -File "$pkg/$d/*.odin") {
    $scanned++; $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
      $n++
      $code = ($line -replace '"([^"\\]|\\.)*"', '""') -replace '//.*$', ''
      $found = @()
      if ($code -match '\b(f16|f32|f64|f16le|f32le|f64le|f16be|f32be|f64be|float|complex\d+|quaternion\d+)\b|\d\.\d') { $found += 'float' }
      if ($code -match '\bdo\b') { $found += 'do' }
      if ($d -eq 'src' -and $code -match '/') { $found += 'divide' }
      if ($d -eq 'src' -and $code -match '%') { $found += 'remainder' }
      foreach ($k in $found) { $hits[$k]++; Write-Host "HIT $k $($f.Name):$n $line" }
    }
  }
}
Need (($hits.Values | Measure-Object -Sum).Sum -eq 0) 'source hygiene'

Write-Host '=== 2. BUILD AND UNIT TESTS (side by side) ==='
$exe = "$t/tubulina-v2.exe"
$a = Begin-Run 'odin' (@('build', "`"$pkg/cli`"") + $flags + "-out:$exe") "$t/build.log"
$b = Begin-Run 'odin' (@('test', "`"$pkg/tests`"") + $flags + "-out:$t/tubulina_tests.exe") "$t/tests.log"
$ea = End-Run $a; $eb = End-Run $b
Need ($ea -eq 0) "build, see $t/build.log.err"
Need ($eb -eq 0) "unit tests, see $t/tests.log.err"
$tests = [regex]::Match([IO.File]::ReadAllText("$t/tests.log") + [IO.File]::ReadAllText("$t/tests.log.err"), 'Finished \d+ tests in \S+ [^\r\n]*').Value # not Get-Content: its lines carry drive objects that ConvertTo-Json walks for minutes
Need ($tests -match 'successful') 'unit test summary not found'

Write-Host '=== 3. GATES, TWICE ==='
foreach ($r in 'run1', 'run2') { Need ((End-Run (Begin-Run $exe @('--out', "$t/$r") "$t/$r/log.txt")) -eq 0) "gates in $r, see $t/$r/log.txt" }
Get-Content "$t/run1/log.txt" | Write-Host
$raw = Sha "$t/run1/tubulina_v2_run_raw.json"
$same = $raw -eq (Sha "$t/run2/tubulina_v2_run_raw.json") -and (Sha "$t/run1/tubulina_v2_snapshot.bin") -eq (Sha "$t/run2/tubulina_v2_snapshot.bin")
Need $same 'the two runs differ'

Write-Host '=== 4. TIMING (before anything runs beside it) ==='
Need ((End-Run (Begin-Run $exe @('--timing', '--out', "$t/run1") "$t/timing.log")) -eq 0) 'timing'
$timing = Json "$t/run1/tubulina_v2_timing.json"
Write-Host "$($timing.status) other load $($timing.'other_load_percent__before__during__after__or_-1_if_not_measured' -join '/') percent"

Write-Host '=== 5. PYTHON CHECK, DAMAGE TESTS, PLANTED FAULTS (side by side) ==='
$a = Begin-Run 'python' @('-I', '-B', "`"$pkg/oracles/verify_tubulina_v2.py`"", "$t/run1/tubulina_v2_run_raw.json", "$t/run1/tubulina_v2_snapshot.bin", "$t/run1/oracle.json") "$t/oracle.log"
$b = Begin-Run $exe @('--tamper-sweep', '--out', "$t/run1") "$t/tamper.log"
$c = Begin-Run $exe @('--byte-flip', '--out', "$t/run1") "$t/flip.log"
& "$pkg/tests/planted-faults.ps1" -Package $pkg -Work "$t/mutants" -Out "$t/run1/planted-faults.json"
$missed = $LASTEXITCODE
$ea = End-Run $a; $eb = End-Run $b; $flip = End-Run $c
Get-Content "$t/oracle.log" | Write-Host
Need ($ea -eq 0) 'Python check'
Need ($eb -eq 0) 'tamper sweep'
Need ($flip -eq 4) "byte flip must exit 4, got $flip"
Need ($missed -eq 0) 'a planted fault was missed'
$faults = Json "$t/run1/planted-faults.json"
$script:cpu += $faults.compiler_cpu_seconds

Write-Host '=== 6. RECEIPT AND MANIFEST ==='
$keep = [ordered]@{ 'tubulina_v2_run_raw.json' = 'FINAL-RUN-RAW.json'; 'tubulina_v2_snapshot.bin' = 'FINAL-SNAPSHOT.bin'; 'oracle.json' = 'FINAL-PYTHON-CHECK.json'
  'tubulina_v2_timing.json' = 'FINAL-TIMING.json'; 'tubulina_v2_tamper.json' = 'FINAL-TAMPER.json'; 'planted-faults.json' = 'FINAL-PLANTED-FAULTS.json'; 'tubulina_v2_usage.json' = 'FINAL-USAGE.json' }
foreach ($k in $keep.Keys) { Copy-Item -Force "$t/run1/$k" "$pkg/receipts/$($keep[$k])" }
$run = Json "$t/run1/tubulina_v2_run_raw.json"; $oracle = Json "$t/run1/oracle.json"; $tamper = Json "$t/run1/tubulina_v2_tamper.json"; $usage = Json "$t/run1/tubulina_v2_usage.json"
$wall = [math]::Round($clock.Elapsed.TotalSeconds, 1)
$cpuTotal = [math]::Round($script:cpu, 1)
$inBudget = $cpuTotal -le 300 -and $wall -le 600 -and $usage.peak_rss_bytes -le 512MB
$gates = [ordered]@{}
foreach ($g in $run.gates) { $gates[$g.gate] = [ordered]@{ verdict = $g.in_program; checks_in_program = $g.checks; failed = $g.failed } }
$gates['V2-G0'] += [ordered]@{ files_scanned = $scanned; hits = $hits; memory = $run.memory; two_runs_identical = $same }
$gates['V2-G7'] += [ordered]@{ python_comparisons = $oracle.total; python_mismatches = $oracle.mismatches; byte_flip_exit = $flip; tamper = $tamper; timing = $timing.status; planted = $faults.planted; caught = $faults.caught }
$receipt = [ordered]@{
  package = 'tubulina-v2-a001'; authority = 'proposed'; decision = 'HOLD'; review = 'AI only; no independent verification'
  scope = 'classical whole-number computation and models of published formulas; no claim about consciousness, biology or quantum hardware'
  imports = [ordered]@{ package = 'tubulina-a001'; files = $used; manifest_sha256 = $donorSeal }
  compiler = "$(odin version)"; flags = $flags -join ' '; bounds_checks = $true; unit_tests = $tests
  binary_sha256 = Sha $exe; binary_bytes = (Get-Item $exe).Length; raw_sha256 = $raw; snapshot_sha256 = Sha "$t/run1/tubulina_v2_snapshot.bin"
  gates = $gates; timing = $timing
  budget = [ordered]@{ within = $inBudget; cpu_seconds_all_steps = $cpuTotal; wall_seconds_all_steps = $wall; gate_run = $usage; note = 'processor time without linkers and helper shells; peak memory is that of the library program, not of the compiler' }
}
[IO.File]::WriteAllText("$pkg/TUBULINA-V2-A001-RECEIPT.json", ($receipt | ConvertTo-Json -Depth 8) + "`n", $utf8)
$root = (Resolve-Path $PSScriptRoot).Path.Length + 1
$lines = Get-ChildItem -Recurse -File $PSScriptRoot | ForEach-Object { $_.FullName.Substring($root) -replace '\\', '/' } |
  Where-Object { $_ -ne 'TUBULINA-V2-A001-MANIFEST.sha256' -and $_ -ne 'WORKBENCH-RECEIPT.json' } | Sort-Object | ForEach-Object { "$(Sha "$pkg/$_")  $_" }
[IO.File]::WriteAllText($manifest, ($lines -join "`n") + "`n", $utf8)
Need (Test-Manifest) 'manifest'
Need $inBudget "over budget: $cpuTotal CPU s, $wall wall s, $($usage.peak_rss_bytes) bytes"
Write-Host "TUBULINA_V2_A001_COMPLETE cpu_s=$cpuTotal wall_s=$wall raw=$raw"
