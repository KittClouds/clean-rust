# Builds, runs, checks and seals theseus-a004. -VerifyManifest only compares the files with the manifest.
# -Reseal rewrites the manifest after documents were added, and refuses if any code, result or receipt changed.
param([switch]$VerifyManifest, [switch]$Reseal)
$ErrorActionPreference = 'Stop'
$pkg = $PSScriptRoot -replace '\\', '/'
$out = 'C:/orraea-odin-target/theseus-a004'
$manifest = "$pkg/THESEUS-A004-MANIFEST.sha256"
$flags = '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-warnings-as-errors'
$results = 'trials.json', 'limits.json', 'slips.json'
function Sha($f) { (Get-FileHash -Algorithm SHA256 $f).Hash.ToLower() }
function Need($ok, $what) { if (-not $ok) { Write-Host "FAILED: $what"; exit 1 } }
function Files { Get-ChildItem -Recurse -File $pkg | Where-Object { $_.Name -notin 'THESEUS-A004-MANIFEST.sha256', 'WORKBENCH-RECEIPT.json' -and $_.FullName -notmatch '__pycache__' } | ForEach-Object { ($_.FullName -replace '\\', '/').Substring($pkg.Length + 1) } | Sort-Object }
function Read-Manifest { $m = [ordered]@{}; foreach ($l in [IO.File]::ReadAllLines($manifest)) { $h, $f = $l -split '  ', 2; $m[$f] = $h }; $m }
function Write-Manifest { [IO.File]::WriteAllText($manifest, ((Files | ForEach-Object { "$(Sha "$pkg/$_")  $_" }) -join "`n") + "`n") }
function Compare-Manifest {
  $m = Read-Manifest
  foreach ($f in $m.Keys) { Need ((Test-Path "$pkg/$f") -and (Sha "$pkg/$f") -eq $m[$f]) "changed: $f" }
  Need ($m.Count -eq @(Files).Count) 'files are missing from the manifest'
  Write-Host "MANIFEST files=$($m.Count) mismatches=0"
}
if ($VerifyManifest) { Compare-Manifest; exit 0 }
if ($Reseal) {
  $m = Read-Manifest
  $kept = '^(src|cli|tests|oracles|trials|demo|rules)/|^receipts/(trials|limits|slips|faults|life)\.json$|\.ps1$|RECEIPT\.json$'
  foreach ($f in $m.Keys) { if ($f -match $kept) { Need ((Test-Path "$pkg/$f") -and (Sha "$pkg/$f") -eq $m[$f]) "sealed file changed: $f" } }
  foreach ($f in Files) { if ($f -match $kept) { Need ($m.Contains($f)) "new sealed file: $f" } }
  Write-Manifest; Compare-Manifest; exit 0
}
$clock = [Diagnostics.Stopwatch]::StartNew()
Remove-Item -Recurse -Force "$out/run1", "$out/run2", "$out/mutants", "$out/faults.json" -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force "$out/run1", "$out/run2", "$pkg/receipts" | Out-Null
& odin build "$pkg/cli" @flags "-out:$out/theseus.exe"; Need ($LASTEXITCODE -eq 0) 'build'
& odin build "$pkg/demo/wasm" -target:freestanding_wasm64p32 -o:speed -no-entry-point "-out:$out/demo.wasm"; Need ($LASTEXITCODE -eq 0) 'page build'
& python -I "$pkg/demo/make_page.py" "$out/demo.wasm"; Need ($LASTEXITCODE -eq 0) 'page'
$ErrorActionPreference = 'Continue' # the test runner writes its log to stderr
$t = & odin test "$pkg/tests" @flags "-out:$out/tests.exe" '-define:ODIN_TEST_THREADS=4' '-define:ODIN_TEST_FANCY=false' 2>&1 | Out-String
$passed = $LASTEXITCODE -eq 0; $ErrorActionPreference = 'Stop'
Need ($passed -and $t -match 'Finished (\d+) tests') "unit tests`n$t"; $units = [int]$Matches[1]
Write-Host "UNIT_TESTS=$units"
# The planted faults do not need the results, and the second run and the Python check do not need each other.
$plant = Start-Job { & python -I "$using:pkg/trials/planted_faults.py" $using:pkg "$using:out/mutants" "$using:out/faults.json"; "EXIT $LASTEXITCODE" }
$l1 = & "$out/theseus.exe" "$out/run1" full 6; $l1 | Where-Object { $_ -match '^(big|hold|slip|THESEUS)' } | Write-Host; Need ($LASTEXITCODE -eq 0) 'first run'
$seconds = [int](($l1 | Select-String 'SECONDS=(\d+)').Matches[0].Groups[1].Value)
$jobs = @($plant,
  (Start-Job { & python -I "$using:pkg/oracles/check_theseus_a004.py" "$using:out/run1" 2; "EXIT $LASTEXITCODE" }),
  (Start-Job { & $using:out/theseus.exe "$using:out/run2" full 6; "EXIT $LASTEXITCODE" }))
$said = foreach ($j in $jobs) { $o = Receive-Job -Wait $j; $o | Where-Object { $_ -match '^(slip|THESEUS|PYTHON|MISM|PLANTED|EXIT|NOT|DID|MISSED)|tests|replay' } | Write-Host; , $o }
foreach ($o in $said) { Need (@($o)[-1] -eq 'EXIT 0') 'second run, Python check or planted faults' }
foreach ($r in $results) { Need ((Sha "$out/run1/$r") -eq (Sha "$out/run2/$r")) "runs differ: $r"; Copy-Item "$out/run1/$r" "$pkg/receipts/$r" }
Need (($said[1] -join "`n") -match 'PYTHON_CHECKS=(\d+) MISMATCHES=0') 'Python check'; $py = [int]$Matches[1]
Copy-Item "$out/faults.json" "$pkg/receipts/faults.json"
$faults = Get-Content -Raw "$pkg/receipts/faults.json" | ConvertFrom-Json
Need ($faults.planted -eq $faults.caught) 'a planted fault was missed'
# receipts/life.json comes from one long run of `theseus.exe outdir full 8 life`; here the trials that end early are run again.
New-Item -ItemType Directory -Force "$out/again" | Out-Null
& "$out/theseus.exe" "$out/again" full 8 again | Out-Null; Need ($LASTEXITCODE -eq 0) 'long lives again'
$said = & python -I "$pkg/oracles/compare_lives.py" "$pkg/receipts/life.json" "$out/again/trials.json"; Write-Host $said
Need ($LASTEXITCODE -eq 0 -and "$said" -match 'LIVES_AGAIN=(\d+) DIFFERENT=0') 'long lives differ'; $again = [int]$Matches[1]
$hashes = [ordered]@{}; foreach ($r in $results + 'life.json') { $hashes[$r] = Sha "$pkg/receipts/$r" }
[ordered]@{
  study = 'theseus-a004'; authority = 'proposed'; decision = 'HOLD'; review = 'AI only'
  results_sha256 = $hashes; two_runs_identical = $true; run_seconds = $seconds
  unit_tests = $units; python_checks = $py; python_mismatches = 0; long_lives_run_again = $again; planted_faults = $faults.planted; caught = $faults.caught
  binary_sha256 = (Sha "$out/theseus.exe"); compiler = "$(odin version)"; build_seconds = [math]::Round($clock.Elapsed.TotalSeconds)
} | ConvertTo-Json -Depth 5 | ForEach-Object { [IO.File]::WriteAllText("$pkg/THESEUS-A004-RECEIPT.json", ($_ -replace "`r", '') + "`n") }
Write-Manifest; Compare-Manifest
Write-Host "THESEUS_A004_COMPLETE seconds=$([math]::Round($clock.Elapsed.TotalSeconds))"
