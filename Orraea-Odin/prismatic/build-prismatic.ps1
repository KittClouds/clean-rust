# Builds PRISMATIC-a001, runs every gate and writes the receipts and manifests. Stops at the first broken step.
# A PARTIAL gate does not stop the build; it is reported in GATE-RECEIPT.json.
param([string]$Seed = "900001")
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$lab = Split-Path $pkg -Parent
$out = "C:/orraea-odin-target/prismatic/final"
$utf8 = New-Object Text.UTF8Encoding $false
$strict = "-vet", "-vet-packages:prismatic,prismatic_gates,prismatic_cold,main", "-warnings-as-errors", "-collection:kitsune=$lab/kitsune-fst/src"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Force "$out/run1", "$out/run2" | Out-Null

function Stop-If([bool]$bad, [string]$why) { if ($bad) { Write-Host "FAILED: $why"; exit 1 } }
function Get-Cpu { [math]::Round((Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples 2 | ForEach-Object { $_.CounterSamples[0].CookedValue } | Measure-Object -Average).Average, 1) }
function Save-Output([string]$path, [string]$exe, [string[]]$with) {
    $text = (& $exe @with) -join "`n"
    $code = $LASTEXITCODE
    [IO.File]::WriteAllText($path, $text + "`n", $utf8)
    Stop-If ($code -ne 0) "$exe $($with -join ' ')"
}

Write-Host "=== 0. DONOR HASHES ==="
python -B "$pkg/python/seal.py" donors "$out/donors-before.json"
Stop-If ($LASTEXITCODE -ne 0) "donor hashes"

Write-Host "=== 1. SOURCE HYGIENE ==="
$hits = 0
foreach ($f in Get-ChildItem -File "$pkg/src/*.odin") {
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        $code = $line -replace '//.*$', ''
        if ($code -match '\b(f16|f32|f64|float)\b|\bdo\b|\s/\s|\s%\s|/=|%=|\b(make|new|append|delete|free)\(|\bcontext\.' -or ($code -match '::.*\bproc\s*\(' )) { Write-Host "HIT $($f.Name):${n}: $line"; $hits++ }
    }
}
Stop-If ($hits -ne 0) "$hits core lines use a float, a division, an allocation or an allocating calling convention"

Write-Host "=== 2. UNIT TESTS ==="
odin test "$pkg/tests" -o:speed $strict "-out:$out/tests.exe"
Stop-If ($LASTEXITCODE -ne 0) "unit tests"

Write-Host "=== 3. BUILD AND SCAN ==="
$exe = "$out/prismatic.exe"
odin build "$pkg/cli" -o:speed -microarch:native $strict "-out:$exe"
Stop-If ($LASTEXITCODE -ne 0) "build"
odin build "$pkg/cli" -o:speed -microarch:native -build-mode:asm $strict "-out:$out/prismatic.S"
Stop-If ($LASTEXITCODE -ne 0) "assembly build"
Save-Output "$out/scan.json" "python" @("-B", "$pkg/python/scan_asm.py", "$out/prismatic.S")

Write-Host "=== 4. NATIVE TIMING ==="
$before = Get-Cpu
for ($wait = 0; $before -gt 15 -and $wait -lt 10; $wait++) { $before = Get-Cpu }
Save-Output "$out/timing.json" $exe @("timing")
$after = Get-Cpu

Write-Host "=== 5. PYTHON ORACLE ==="
Save-Output "$pkg/fixtures/native-fixtures.json" $exe @("fixtures")
Save-Output "$out/oracle.json" "python" @("-B", "$pkg/python/oracle.py", "$pkg/fixtures/native-fixtures.json")

Write-Host "=== 6. GATES, TWICE ==="
$bad = 0
foreach ($r in "run1", "run2") {
    $p = Start-Process -FilePath $exe -ArgumentList "gates", "$out/$r", "all", $Seed -NoNewWindow -PassThru -RedirectStandardError "$out/$r/log.txt"
    $null = $p.Handle # keeps the exit code readable
    $p.WaitForExit()
    if ($p.ExitCode -ne 0) { $bad = 1 }
}
Write-Host ([IO.File]::ReadAllText("$out/run1/log.txt"))

Save-Output "$out/inherited.json" "python" @("-B", "$pkg/python/inherited.py", "$out/run1/gates.json")
Write-Host "=== 7. TOURNAMENT ON THE SAME UNSEEN BLOCK, SETTINGS ALREADY FROZEN ==="
Save-Output "$out/tournament.json" $exe @("tune", $Seed)

Write-Host "=== 8. PLANTED FAULTS ==="
Save-Output "$out/mutations.json" "python" @("-B", "$pkg/python/mutations.py", $pkg, "$out/mutants")

Write-Host "=== 9. RECEIPTS AND MANIFESTS ==="
$env_ = [ordered]@{ compiler = "$(odin version)"; build = "-o:speed -microarch:native -vet -warnings-as-errors"; binary_sha256 = (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower(); unit_tests = "PASS"; source_hits = $hits; cpu = @($before, $after) }
[IO.File]::WriteAllText("$out/build.json", ($env_ | ConvertTo-Json), $utf8)
python -B "$pkg/python/seal.py" receipts $out
$sealed = $LASTEXITCODE
python -B "$pkg/python/seal.py" manifests
Stop-If ($LASTEXITCODE -ne 0) "manifests"
Stop-If ($bad -ne 0 -or $sealed -ne 0) "at least one gate or check failed; see GATE-RECEIPT.json"
Write-Host "PRISMATIC_A001_COMPLETE=true"
