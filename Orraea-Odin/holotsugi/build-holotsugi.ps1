# Checks, builds and seals holotsugi-a001. -VerifyManifest only compares the files with the manifest.
param([switch]$VerifyManifest)
$ErrorActionPreference = 'Stop'
$pkg = $PSScriptRoot -replace '\\', '/'
$out = 'C:/orraea-odin-target/holotsugi'
$manifest = "$pkg/HOLOTSUGI-A001-MANIFEST.sha256"
$flags = '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-warnings-as-errors'
function Sha($f) { (Get-FileHash -Algorithm SHA256 $f).Hash.ToLower() }
function Need($ok, $what) { if (-not $ok) { Write-Host "FAILED: $what"; exit 1 } }
function Files { Get-ChildItem -Recurse -File $pkg | Where-Object { $_.Name -notin 'HOLOTSUGI-A001-MANIFEST.sha256', 'WORKBENCH-RECEIPT.json' -and $_.FullName -notmatch '__pycache__' } | ForEach-Object { ($_.FullName -replace '\\', '/').Substring($pkg.Length + 1) } | Sort-Object }
function Compare-Manifest {
  $lines = [IO.File]::ReadAllLines($manifest)
  foreach ($l in $lines) { $h, $f = $l -split '  ', 2; Need ((Test-Path "$pkg/$f") -and (Sha "$pkg/$f") -eq $h) "changed: $f" }
  Need ($lines.Count -eq @(Files).Count) 'files are missing from the manifest'
  Write-Host "MANIFEST files=$($lines.Count) mismatches=0"
}
if ($VerifyManifest) { Compare-Manifest; exit 0 }
$clock = [Diagnostics.Stopwatch]::StartNew()

foreach ($f in Get-ChildItem "$pkg/src", "$pkg/cli" -Filter *.odin) {
  $text = [IO.File]::ReadAllText($f.FullName) -replace '//[^\n]*', ''
  Need ($text -notmatch '\b(f16|f32|f64|foreign|do)\b' -and $text -notmatch 'no_bounds_check') "forbidden word in $($f.Name)"
  if ($f.DirectoryName -match 'src$') { Need ($text -notmatch '(?<!core:math)[/%]') "division in $($f.Name)" }
}
New-Item -ItemType Directory -Force "$out/run1", "$out/run2" | Out-Null
odin build "$pkg/cli" @flags "-out:$out/holotsugi.exe"; Need ($LASTEXITCODE -eq 0) 'build'
& "$out/holotsugi.exe" "$out/run1"; Need ($LASTEXITCODE -eq 0) 'gates'
& "$out/holotsugi.exe" "$out/run2" | Out-Null; Need ($LASTEXITCODE -eq 0) 'second run'
Need ((Sha "$out/run1/run.json") -eq (Sha "$out/run2/run.json")) 'the two runs differ'
& "$out/holotsugi.exe" --timing $out | Out-Null; Need ($LASTEXITCODE -eq 0) 'timing'
$old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
$tests = (odin test "$pkg/tests" @flags "-out:$out/tests.exe" 2>&1 | Out-String); $code = $LASTEXITCODE; $ErrorActionPreference = $old
Need ($code -eq 0 -and $tests -match 'Finished (\d+) tests') 'unit tests'; $units = [int]$Matches[1]
python -I -B "$pkg/oracles/verify_holotsugi.py" "$out/run1/run.json" "$out/python.json"; Need ($LASTEXITCODE -eq 0) 'Python check'
python -B "$pkg/tests/planted-faults.py" $pkg "$out/mutants" "$out/faults.json"; Need ($LASTEXITCODE -eq 0) 'planted faults'

Copy-Item "$out/run1/run.json" "$pkg/receipts/run.json"
foreach ($n in 'timing', 'python', 'faults') { Copy-Item "$out/$n.json" "$pkg/receipts/$n.json" }
$run = Get-Content -Raw "$pkg/receipts/run.json" | ConvertFrom-Json
$faults = Get-Content -Raw "$pkg/receipts/faults.json" | ConvertFrom-Json
$py = Get-Content -Raw "$pkg/receipts/python.json" | ConvertFrom-Json
[ordered]@{
  tile = 'holotsugi-a001'; authority = 'proposed'; decision = 'HOLD'; review = 'AI only'
  gates = $run.gates; run_sha256 = (Sha "$pkg/receipts/run.json"); two_runs_identical = $true
  unit_tests = $units; python_comparisons = $py.comparisons; python_mismatches = $py.mismatches
  planted_faults = $faults.planted; caught = $faults.caught
  binary_sha256 = (Sha "$out/holotsugi.exe"); compiler = "$(odin version)"; build_seconds = [math]::Round($clock.Elapsed.TotalSeconds)
} | ConvertTo-Json -Depth 5 | ForEach-Object { [IO.File]::WriteAllText("$pkg/HOLOTSUGI-A001-RECEIPT.json", ($_ -replace "`r", '') + "`n") }
[IO.File]::WriteAllText($manifest, ((Files | ForEach-Object { "$(Sha "$pkg/$_")  $_" }) -join "`n") + "`n")
Compare-Manifest
Write-Host "HOLOTSUGI_A001_COMPLETE seconds=$([math]::Round($clock.Elapsed.TotalSeconds)) run=$(Sha "$pkg/receipts/run.json")"
