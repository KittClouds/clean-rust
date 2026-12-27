# Builds, judges, checks and seals blastema-a002. -VerifyManifest only compares the files with the manifest.
# -Reseal rewrites the manifest after documents were added, and refuses if any code, result or receipt changed.
# The genomes come from `blastema grow` (receipts/contest.csv); growing them again takes about a minute each. Round one lies sealed in receipts/round-one.
param([switch]$VerifyManifest, [switch]$Reseal)
$ErrorActionPreference = 'Stop'
$pkg = $PSScriptRoot -replace '\\', '/'
$out = 'C:/orraea-odin-target/blastema-a002'
$manifest = "$pkg/BLASTEMA-A002-MANIFEST.sha256"
$flags = '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-warnings-as-errors'
$results = 'final.csv', 'size.csv', 'versus.csv', 'lives.csv', 'homes.csv', 'senses.csv', 'hear.csv', 'blind.csv'
function Sha($f) { (Get-FileHash -Algorithm SHA256 $f).Hash.ToLower() }
function Need($ok, $what) { if (-not $ok) { Write-Host "FAILED: $what"; exit 1 } }
function Files { Get-ChildItem -Recurse -File $pkg | Where-Object { $_.Name -notin 'BLASTEMA-A002-MANIFEST.sha256', 'WORKBENCH-RECEIPT.json' -and $_.FullName -notmatch '__pycache__' } | ForEach-Object { ($_.FullName -replace '\\', '/').Substring($pkg.Length + 1) } | Sort-Object }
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
  $kept = '^(src|cli|tests|oracles|trials|demo|genomes|receipts)/|\.ps1$|RECEIPT\.json$'
  foreach ($f in $m.Keys) { if ($f -match $kept) { Need ((Test-Path "$pkg/$f") -and (Sha "$pkg/$f") -eq $m[$f]) "sealed file changed: $f" } }
  foreach ($f in Files) { if ($f -match $kept) { Need ($m.Contains($f)) "new sealed file: $f" } }
  Write-Manifest; Compare-Manifest; exit 0
}
$clock = [Diagnostics.Stopwatch]::StartNew()
Remove-Item -Recurse -Force "$out/run1", "$out/run2", "$out/mutants", "$out/faults.json" -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force "$out/run1", "$out/run2", "$pkg/receipts" | Out-Null
& odin build "$pkg/cli" @flags "-out:$out/blastema.exe"; Need ($LASTEXITCODE -eq 0) 'build'
& python -I "$pkg/demo/make_page.py"; Need ($LASTEXITCODE -eq 0) 'page'
$ErrorActionPreference = 'Continue' # the test runner writes its log to stderr
$t = & odin test "$pkg/tests" @flags "-out:$out/tests.exe" '-define:ODIN_TEST_THREADS=4' '-define:ODIN_TEST_FANCY=false' 2>&1 | Out-String
$passed = $LASTEXITCODE -eq 0; $ErrorActionPreference = 'Stop'
Need ($passed -and $t -match 'Finished (\d+) tests') "unit tests`n$t"; $units = [int]$Matches[1]
Write-Host "UNIT_TESTS=$units"
# both rounds are judged twice, all four side by side; round one with its own cells in its own worlds
$from = @{ 1 = "$pkg/receipts/round-one/genomes"; 2 = "$pkg/genomes" }; $sealed = @{ 1 = "$pkg/receipts/round-one"; 2 = "$pkg/receipts" }
$jobs = foreach ($r in 2, 1) { foreach ($n in 1, 2) { Start-Job -ArgumentList $r, "$out/blastema.exe", $from[$r], "$out/run$n/$r" {
  param($r, $exe, $from, $to)
  New-Item -ItemType Directory -Force $to | Out-Null
  & $exe $r judge $from $to; $bad = $LASTEXITCODE
  & $exe $r senses $from "$to/senses.csv"; $bad += $LASTEXITCODE
  & $exe $r hear $from $to | Out-Null; "EXIT $($bad + $LASTEXITCODE)" } } }
$said = foreach ($j in $jobs) { $o = Receive-Job -Wait $j; , $o }
$said[0] | Write-Host -Separator "`n"
& "$out/blastema.exe" 2 beat "$pkg/genomes" "$pkg/receipts/beat.csv"; Need ($LASTEXITCODE -eq 0) 'beat'
foreach ($o in $said) { Need (@($o)[-1] -eq 'EXIT 0') 'judge' }
foreach ($r in 1, 2) { foreach ($f in $results) {
  Need ((Sha "$out/run1/$r/$f") -eq (Sha "$out/run2/$r/$f")) "runs differ: $r $f"
  if ($r -eq 1) { Need ((Sha "$out/run1/1/$f") -eq (Sha "$($sealed[1])/$f")) "round one has changed: $f" } else { Copy-Item "$out/run1/2/$f" "$pkg/receipts/$f" } } }
$checks = 0
$jobs = foreach ($r in 1, 2) { Start-Job -ArgumentList $r, "$pkg/oracles/verify_blastema.py", $from[$r], $sealed[$r] { param($r, $py, $from, $in) & python -I -B $py $r $from $in; "EXIT $LASTEXITCODE" } }
foreach ($j in $jobs) { $py = "$(Receive-Job -Wait $j)"; Write-Host $py; Need ($py -match 'checks (\d+) mismatches 0 EXIT 0') 'Python replay'; $checks += [int]$Matches[1] }
$page = & node "$pkg/oracles/page_replay.js" $pkg "$pkg/receipts/lives.csv"; Write-Host $page; Need ($LASTEXITCODE -eq 0) 'page replay'
& python -I -B "$pkg/trials/planted_faults.py" $pkg "$out/mutants" "$out/faults.json" | Write-Host; Need ($LASTEXITCODE -eq 0) 'planted faults'
Copy-Item "$out/faults.json" "$pkg/receipts/faults.json"
$faults = Get-Content -Raw "$pkg/receipts/faults.json" | ConvertFrom-Json
$hashes = [ordered]@{}; foreach ($r in $results + 'contest.csv' + 'beat.csv') { $hashes[$r] = Sha "$pkg/receipts/$r" }
[ordered]@{
  study = 'blastema-a002'; authority = 'proposed'; decision = 'HOLD'; review = 'AI only'
  results_sha256 = $hashes; two_runs_identical = $true; unit_tests = $units; python_checks = $checks; python_mismatches = 0
  planted_faults = $faults.planted; caught = $faults.caught; binary_sha256 = (Sha "$out/blastema.exe"); compiler = "$(odin version)"; build_seconds = [math]::Round($clock.Elapsed.TotalSeconds)
} | ConvertTo-Json -Depth 5 | ForEach-Object { [IO.File]::WriteAllText("$pkg/BLASTEMA-A002-RECEIPT.json", ($_ -replace "`r", '') + "`n") }
Write-Manifest; Compare-Manifest
Write-Host "BLASTEMA_A002_COMPLETE seconds=$([math]::Round($clock.Elapsed.TotalSeconds))"
