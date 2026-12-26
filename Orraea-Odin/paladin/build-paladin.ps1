# Builds and checks PALADIN-a001: every charter gate (PA-G0..PA-G6). Stops with a nonzero code at the first failure.
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$lab = Split-Path $pkg -Parent
$out = "C:\orraea-odin-target\paladin"
$ebch = "$lab\exuvia\src\exuvia_dark_ebch.odin"
$ebchSha = "1ce5cb0cea11205a4ee9ac79b9852e8132d150ab87f34b9ea040375a52439b48"
$strict = "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Stop-If([bool]$bad, [string]$why, [int]$code) { if ($bad) { Write-Host "FAILED: $why"; exit $code } }
function Get-Cpu { [math]::Round((Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples 2 | ForEach-Object { $_.CounterSamples[0].CookedValue } | Measure-Object -Average).Average, 1) }

Write-Host "=== 0. PINNED EBCH TABLE ==="
Stop-If (-not (Test-Path -LiteralPath $ebch)) "exuvia_dark_ebch.odin is missing" 2
Stop-If ((Get-Sha $ebch) -ne $ebchSha) "exuvia_dark_ebch.odin has changed" 2
Write-Host "EXUVIA_EBCH=OK"

Write-Host "=== 1. HYGIENE ==="
$hits = 0
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\gates\*.odin", "$pkg\cold\*.odin", "$pkg\cli\*.odin") {
    $n = 0
    foreach ($line in Get-Content -LiteralPath $f.FullName) {
        $n++
        $code = $line -replace '//.*$', ''
        if ($code -match '\b(f16|f32|f64|float)\b|\bdo\b|\bbright_eye\b|\bocellus_abi_v2\b|\s/\s|\s%\s') { Write-Host "HIT $($f.Name):${n}: $line"; $hits++ }
    }
}
Stop-If ($hits -ne 0) "$hits lines use a float, a division, 'do' or a forbidden package" 2
Write-Host "HYGIENE_HITS=0"

Write-Host "=== 2. TESTS ==="
odin test "$pkg\src" $strict -out:"$out\paladin_src_test.exe"
Stop-If ($LASTEXITCODE -ne 0) "src tests" 1
odin test "$pkg\gates" -o:speed $strict -out:"$out\paladin_gates_test.exe"
Stop-If ($LASTEXITCODE -ne 0) "gate tests" 1

Write-Host "=== 3. BUILD ==="
$exe = "$out\paladin_a001.exe"
odin build "$pkg\cli" -o:speed -microarch:native $strict "-collection:kitsune=$lab\kitsune-fst\src" -out:$exe
Stop-If ($LASTEXITCODE -ne 0) "build" 1

Write-Host "=== 4. TIMING ==="
$before = Get-Cpu
for ($wait = 0; $before -gt 15 -and $wait -lt 10; $wait++) { $before = Get-Cpu } # up to 20 s for a quiet moment, then measured once
& $exe --out-dir $out --timing
Stop-If ($LASTEXITCODE -ne 0) "timing" 1
$after = Get-Cpu
$quiet = if ([math]::Max($before, $after) -le 15) { "QUIET_HOST" } else { "QUIET_HOST_BLOCKED" }
Write-Host "$quiet cpu_before=$before% cpu_after=$after%"

Write-Host "=== 5. GATES, TWICE ==="
foreach ($r in "run1", "run2") {
    & $exe --out-dir "$out\$r"
    Stop-If ($LASTEXITCODE -ne 0) "gates in $r" 1
}

Write-Host "=== 6. TAMPER CHECKS AND INDEPENDENT ORACLE ==="
& $exe --out-dir $out --byte-flip
Stop-If ($LASTEXITCODE -ne 4) "a damaged cold store was accepted" 1
$sweep = Start-Process -FilePath $exe -ArgumentList "--out-dir", $out, "--tamper-sweep" -NoNewWindow -PassThru -RedirectStandardOutput "$out\sweep.txt"
$null = $sweep.Handle # keeps the exit code readable
$oracle = python -I -B "$pkg\oracles\verify_paladin.py" "$out\run1\paladin_run_raw.json" "$out\run2\paladin_run_raw.json" $ebch
$oracleCode = $LASTEXITCODE
$sweep.WaitForExit()
$sweepText = [IO.File]::ReadAllText("$out\sweep.txt").Trim()
$oracle; Write-Host $sweepText
Stop-If ($oracleCode -ne 0) "oracle" 1
Stop-If ($sweep.ExitCode -ne 0) "tamper sweep" 1

Write-Host "=== 7. RECEIPT AND MANIFEST ==="
$utf8 = New-Object Text.UTF8Encoding $false
$t = Get-Content -Raw "$out\paladin_timing.json" | ConvertFrom-Json
$timing = [ordered]@{ host = $quiet; cpu_before_percent = $before; cpu_after_percent = $after }
foreach ($o in "BCH64", "BB72", "LATTICE", "STREAM", "MORPH") { $timing[$o] = [ordered]@{ p50_ps = $t.$o.p50_ps; p95_ps = $t.$o.p95_ps } }
$receipt = [ordered]@{
    package = "paladin-a001"; authority = "proposed"; decision = "HOLD"; review = "AI-only"
    gates = [ordered]@{ "PA-G0" = "PASS"; "PA-G1" = "PASS"; "PA-G2" = "PASS"; "PA-G3" = "PASS"; "PA-G4" = "PASS"; "PA-G5" = "PASS"; "PA-G6" = "$(if ($quiet -eq 'QUIET_HOST') { 'PASS' } else { 'PASS_WITH_QUIET_HOST_BLOCKED' })" }
    run_json_sha256 = Get-Sha "$out\run1\paladin_run_raw.json"
    runs_byte_identical = $true; oracle = @($oracle | ForEach-Object { "$_" }); tamper_sweep = $sweepText
    timing = $timing
}
[IO.File]::WriteAllText("$pkg\PALADIN-A001-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 5) -replace "`r`n", "`n") + "`n", $utf8)
$manifest = "$pkg\PALADIN-A001-MANIFEST.sha256"
$lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.FullName -ne $manifest } |
    ForEach-Object { "$(Get-Sha $_.FullName) *$($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
[IO.File]::WriteAllText($manifest, ($lines -join "`n") + "`n", $utf8)
$bad = @(Get-Content -LiteralPath $manifest | Where-Object { (Get-Sha "$pkg\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
Stop-If ($bad -ne 0) "$bad files do not match the manifest" 1
Write-Host "MANIFEST_FILES=$($lines.Count) MISMATCHES=0"
Write-Host "PALADIN_A001_BUILD_AND_VERIFY_COMPLETE=true"
