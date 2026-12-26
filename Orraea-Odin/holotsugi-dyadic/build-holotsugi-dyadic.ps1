# Builds, runs, checks and seals holotsugi-dyadic-a001. -VerifyManifest only compares the files with the manifest.
# -Reseal rewrites the manifest after documents or trial logs were added, and refuses if any code, result or receipt changed.
param([switch]$VerifyManifest, [switch]$Reseal)
$ErrorActionPreference = 'Stop'
$pkg = $PSScriptRoot -replace '\\', '/'
$out = 'C:/orraea-odin-target/holotsugi-dyadic'
$manifest = "$pkg/HOLOTSUGI-DYADIC-A001-MANIFEST.sha256"
$flags = '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-warnings-as-errors'
$results = 'codes.json', 'spans.json', 'curves.json', 'cases.json'
function Sha($f) { (Get-FileHash -Algorithm SHA256 $f).Hash.ToLower() }
function Need($ok, $what) { if (-not $ok) { Write-Host "FAILED: $what"; exit 1 } }
function Files { Get-ChildItem -Recurse -File $pkg | Where-Object { $_.Name -notin 'HOLOTSUGI-DYADIC-A001-MANIFEST.sha256', 'WORKBENCH-RECEIPT.json' -and $_.FullName -notmatch '__pycache__' } | ForEach-Object { ($_.FullName -replace '\\', '/').Substring($pkg.Length + 1) } | Sort-Object }
function Compare-Manifest {
  $lines = [IO.File]::ReadAllLines($manifest)
  foreach ($l in $lines) { $h, $f = $l -split '  ', 2; Need ((Test-Path "$pkg/$f") -and (Sha "$pkg/$f") -eq $h) "changed: $f" }
  Need ($lines.Count -eq @(Files).Count) 'files are missing from the manifest'
  Write-Host "MANIFEST files=$($lines.Count) mismatches=0"
}
if ($VerifyManifest) { Compare-Manifest; exit 0 }
if ($Reseal) {
  $lines = [IO.File]::ReadAllLines($manifest)
  $sealed = @{}; foreach ($l in $lines) { $h, $f = $l -split '  ', 2; $sealed[$f] = $h }
  foreach ($f in $sealed.Keys) {
    if ($f -match '^(src|cli|tests|oracles|trials)/' -or $f -like 'build-*.ps1' -or $f -like 'receipts/*.json' -or $f -like '*-RECEIPT.json') {
      Need ((Test-Path "$pkg/$f") -and (Sha "$pkg/$f") -eq $sealed[$f]) "changed since the seal: $f"
    }
  }
  foreach ($f in Files) { Need (-not ($f -match '^(src|cli|tests|oracles)/') -or $sealed.ContainsKey($f)) "new code since the seal: $f" }
  [IO.File]::WriteAllText($manifest, ((Files | ForEach-Object { "$(Sha "$pkg/$_")  $_" }) -join "`n") + "`n")
  Compare-Manifest; exit 0
}
$clock = [Diagnostics.Stopwatch]::StartNew()

Remove-Item -Recurse -Force "$out/run1", "$out/run2" -ErrorAction SilentlyContinue
odin build "$pkg/cli" @flags "-out:$out/holotsugi-dyadic.exe"; Need ($LASTEXITCODE -eq 0) 'build'
$old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
$tests = (odin test "$pkg/tests" @flags '-define:ODIN_TEST_THREADS=4' "-out:$out/tests.exe" 2>&1 | Out-String); $code = $LASTEXITCODE; $ErrorActionPreference = $old
Need ($code -eq 0 -and $tests -match 'Finished (\d+) tests') 'unit tests'; $units = [int]$Matches[1]
$t1 = [Diagnostics.Stopwatch]::StartNew()
& "$out/holotsugi-dyadic.exe" "$out/run1"; Need ($LASTEXITCODE -eq 0) 'first run'
$runSeconds = [math]::Round($t1.Elapsed.TotalSeconds)
& "$out/holotsugi-dyadic.exe" "$out/run2" | Out-Null; Need ($LASTEXITCODE -eq 0) 'second run'
foreach ($r in $results) { Need ((Sha "$out/run1/$r") -eq (Sha "$out/run2/$r")) "the two runs differ in $r" }
$py = (python -I -B "$pkg/oracles/check_dyadic.py" "$out/run1" 6 | Out-String); Need ($LASTEXITCODE -eq 0) 'Python check'
Write-Host $py.Trim()
Need ($py -match 'PYTHON_CHECKS=(\d+) MISMATCHES=0') 'Python check output'; $pyChecks = [int]$Matches[1]
python -B "$pkg/trials/planted_faults.py" $pkg "$out/mutants" "$out/faults.json"; Need ($LASTEXITCODE -eq 0) 'planted faults'

New-Item -ItemType Directory -Force "$pkg/receipts" | Out-Null
foreach ($r in $results) { Copy-Item "$out/run1/$r" "$pkg/receipts/$r" }
Copy-Item "$out/faults.json" "$pkg/receipts/faults.json"
$faults = Get-Content -Raw "$pkg/receipts/faults.json" | ConvertFrom-Json
$hashes = [ordered]@{}; foreach ($r in $results) { $hashes[$r] = Sha "$pkg/receipts/$r" }
[ordered]@{
  study = 'holotsugi-dyadic-a001'; authority = 'proposed'; decision = 'HOLD'; review = 'AI only'
  results_sha256 = $hashes; two_runs_identical = $true; run_seconds = $runSeconds
  unit_tests = $units; python_checks = $pyChecks; python_mismatches = 0
  planted_faults = $faults.planted; caught = $faults.caught
  binary_sha256 = (Sha "$out/holotsugi-dyadic.exe"); compiler = "$(odin version)"; build_seconds = [math]::Round($clock.Elapsed.TotalSeconds)
} | ConvertTo-Json -Depth 5 | ForEach-Object { [IO.File]::WriteAllText("$pkg/HOLOTSUGI-DYADIC-A001-RECEIPT.json", ($_ -replace "`r", '') + "`n") }
[IO.File]::WriteAllText($manifest, ((Files | ForEach-Object { "$(Sha "$pkg/$_")  $_" }) -join "`n") + "`n")
Compare-Manifest
Write-Host "HOLOTSUGI_DYADIC_A001_COMPLETE seconds=$([math]::Round($clock.Elapsed.TotalSeconds))"
