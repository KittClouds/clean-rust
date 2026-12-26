# Builds and checks ntt-a001: gates NT-G0 to NT-G7. Stops with a nonzero code at the first failure.
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\ntt"
$exe = "$out\ntt_a001.exe"
$flags = "-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
New-Item -ItemType Directory -Force -Path $out | Out-Null
$clock = [Diagnostics.Stopwatch]::StartNew()
$use = @{ cpu = 0.0; peak = 0L } # programs this script runs; the compiler is counted apart

function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Stop-If([bool]$bad, [string]$why) { if ($bad) { Write-Host "FAILED: $why"; exit 1 } }
# Runs a program, prints what it wrote, and returns its exit code. Adds up processor time and memory.
function Invoke-Counted([string]$file, [string[]]$arguments, [string]$log) {
    $p = Start-Process $file -ArgumentList $arguments -NoNewWindow -PassThru -RedirectStandardOutput $log
    $null = $p.Handle # keeps the exit code and the counters readable
    while (-not $p.WaitForExit(50)) { $p.Refresh(); $use.peak = [math]::Max($use.peak, $p.PeakWorkingSet64) }
    $use.cpu += $p.TotalProcessorTime.TotalSeconds
    [IO.File]::ReadAllLines($log) | Write-Host
    return $p.ExitCode
}

Write-Host "=== 1. HYGIENE ==="
$count = [ordered]@{ float_hits = 0; do_hits = 0; divmod_hits = 0; foreign_packages = 0 }
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\cold\*.odin", "$pkg\cli\*.odin") {
    $core = $f.Directory.Name -eq "src"
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        $code = $line -replace '//.*$', ''
        $bare = $code -replace '"(\\.|[^"\\])*"', '""'
        $hits = @()
        if ($bare -match '\b(f16|f32|f64|float)\b|\b\d+\.\d') { $hits += "float_hits" }
        if ($bare -match '\bdo\b') { $hits += "do_hits" }
        if ($core -and $bare -match '[/%]') { $hits += "divmod_hits" }
        if ($code -match '^\s*import\b' -and $code -notmatch '"(core|base):' -and ($core -or $code -notmatch '"\.\./(src|cold)"')) { $hits += "foreign_packages" }
        foreach ($h in $hits) { Write-Host "$h $($f.Directory.Name)/$($f.Name):${n}: $line"; $count[$h]++ }
    }
}
Write-Host (($count.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join " ")
Stop-If (($count.Values | Measure-Object -Sum).Sum -ne 0) "hygiene"

Write-Host "=== 2. TESTS AND BUILD ==="
odin test "$pkg\tests" $flags "-out:$out\ntt_test.exe"
Stop-If ($LASTEXITCODE -ne 0) "tests"
odin build "$pkg\cli" $flags "-out:$exe"
Stop-If ($LASTEXITCODE -ne 0) "build"

Write-Host "=== 3. TIMING ==="
Stop-If ((Invoke-Counted $exe @("--timing", "--out-dir", $out) "$out\timing.txt") -ne 0) "timing"

Write-Host "=== 4. GATES, TWICE ==="
foreach ($r in "run1", "run2") { Stop-If ((Invoke-Counted $exe @("--out-dir", "$out\$r") "$out\$r.txt") -ne 0) "gates in $r" }

Write-Host "=== 5. DAMAGE AND PYTHON VERIFIER ==="
Stop-If ((Invoke-Counted $exe @("--verify", "$out\run1\ntt_snapshot.bin") "$out\verify.txt") -ne 0) "an intact snapshot was refused"
Stop-If ((Invoke-Counted $exe @("--byte-flip", "--out-dir", $out) "$out\flip.txt") -ne 4) "a damaged snapshot did not exit 4"
Stop-If ((Invoke-Counted $exe @("--tamper-sweep") "$out\sweep.txt") -ne 0) "tamper sweep"
Stop-If ((Invoke-Counted "python" @("-I", "-B", "`"$pkg\oracles\verify_ntt.py`"", "$out\run1", "$out\run2") "$out\oracle.txt") -ne 0) "python verifier"

Write-Host "=== 6. BUDGET, RECEIPT, MANIFEST ==="
$wall = [math]::Round($clock.Elapsed.TotalSeconds, 1)
$cpu = [math]::Round($use.cpu, 1)
$peak = [math]::Round($use.peak / 1MB, 1)
Write-Host "wall_s=$wall cpu_s=$cpu peak_rss_mib=$peak"
Stop-If ($wall -gt 600 -or $cpu -gt 300 -or $peak -gt 512) "budget"
$utf8 = New-Object Text.UTF8Encoding $false
$t = [IO.File]::ReadAllText("$out\ntt_timing.json") | ConvertFrom-Json
$timing = [ordered]@{}
foreach ($p in $t.PSObject.Properties) { if ($p.Name -ne "sink") { $timing[$p.Name] = $p.Value } }
$receipt = [ordered]@{
    package = "ntt-a001"; authority = "proposed"; decision = "HOLD"; review = "ai_only_self_audit"
    gates = [ordered]@{}
    hygiene = $count
    budget = [ordered]@{ wall_seconds = $wall; cpu_seconds_without_compiler = $cpu; peak_rss_mib = $peak }
    run_outputs = [ordered]@{}
    python_verifier = [IO.File]::ReadAllLines("$out\oracle.txt")[-1]
    tamper_sweep = [IO.File]::ReadAllLines("$out\sweep.txt")[-1]
    timing = $timing
}
foreach ($g in 0..7) { $receipt.gates["NT-G$g"] = "PASS" }
foreach ($f in Get-ChildItem -File "$out\run1") { $receipt.run_outputs[$f.Name] = Get-Sha $f.FullName }
# Breakage results count only if they cover every breakage and are newer than the code they describe.
$mutants = "$out\mutants\MUTANTS.json"
$newest = Get-ChildItem -File -Recurse "$pkg\src", "$pkg\cold", "$pkg\tests", "$pkg\cli", "$pkg\oracles" | Sort-Object LastWriteTime | Select-Object -Last 1
if ((Test-Path -LiteralPath $mutants) -and (Get-Item -LiteralPath $mutants).LastWriteTime -gt $newest.LastWriteTime) {
    $m = [IO.File]::ReadAllText($mutants) | ConvertFrom-Json
    if ($m.complete) { $receipt["deliberate_breakages"] = [ordered]@{ tried = $m.breakages; caught = $m.caught; control_clean = $m.control_clean } }
}
[IO.File]::WriteAllText("$pkg\NTT-A001-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 5) -replace "`r`n", "`n") + "`n", $utf8)
$manifest = "$pkg\NTT-A001-MANIFEST.sha256"
$lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.FullName -ne $manifest } |
    ForEach-Object { "$(Get-Sha $_.FullName) *$($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
[IO.File]::WriteAllText($manifest, ($lines -join "`n") + "`n", $utf8)
$bad = 0
foreach ($line in [IO.File]::ReadAllLines($manifest)) { if ((Get-Sha "$pkg\$($line.Substring(66))") -ne $line.Substring(0, 64)) { $bad++ } }
Stop-If ($bad -ne 0) "manifest"
Write-Host "MANIFEST_FILES=$($lines.Count) mismatches=$bad"
Write-Host "NTT_A001_BUILD_AND_VERIFY_COMPLETE=true"
