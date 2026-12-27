# Builds, judges, checks and seals harmonia-a002. -VerifyManifest only compares the files with the manifest.
# Every run must give the sealed results again. About fifteen minutes.
param([switch]$VerifyManifest)
$ErrorActionPreference = 'Stop'
$pkg = $PSScriptRoot -replace '\\', '/'; $house = Split-Path $PSScriptRoot
$out = 'C:/orraea-odin-target/harmonia-a002'; $manifest = "$pkg/HARMONIA-A002-MANIFEST.sha256"
$own = 'HARMONIA-A002-MANIFEST.sha256', 'WORKBENCH-RECEIPT.json'
$results = 'lives.csv', 'joined.csv', 'transfer.csv', 'practice.txt'
$flags = '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-packages:main,unmet,harmonia_mind,harmonia_mind_test', '-warnings-as-errors', "-collection:kitsune=$house/kitsune-fst/src"
function Sha($f) { (Get-FileHash -Algorithm SHA256 $f).Hash.ToLower() }
function Need($ok, $what) { if (-not $ok) { Write-Host "FAILED: $what"; exit 1 } }
function Files { Get-ChildItem -Recurse -File $pkg | Where-Object { $_.Name -notin $own -and $_.FullName -notmatch '__pycache__' } | ForEach-Object { ($_.FullName -replace '\\', '/').Substring($pkg.Length + 1) } | Sort-Object }
function Compare-Manifest {
  $lines = [IO.File]::ReadAllLines($manifest)
  foreach ($l in $lines) { $h, $f = $l -split '  ', 2; Need ((Test-Path "$pkg/$f") -and (Sha "$pkg/$f") -eq $h) "changed: $f" }
  Need ($lines.Count -eq @(Files).Count) 'files are missing from the manifest'
  Write-Host "MANIFEST files=$($lines.Count) mismatches=0"
}
if ($VerifyManifest) { Compare-Manifest; exit 0 }
$clock = [Diagnostics.Stopwatch]::StartNew()
New-Item -ItemType Directory -Force "$out/run" | Out-Null
foreach ($f in Get-ChildItem "$pkg/src/*.odin") { Need (-not (Select-String -Path $f -Pattern '\bf(16|32|64)\b|\bnew\(|\bmake\(|import "\.\./\.\./(?!harmonia/src)' -Quiet)) "floats, heap or a foreign import in $($f.Name)" }
# When the machine is out of memory the compiler or linker dies at random. Compiling is tried again, testing is not.
function Compile($dir, $exe, $more) {
  $ErrorActionPreference = 'Continue'
  foreach ($try in 1..5) { $said = & odin build $dir @flags "-out:$exe" @more 2>&1 | Out-String; if ($LASTEXITCODE -eq 0) { return }; Start-Sleep 5 }
  Need $false "build $dir`n$said"
}
Compile "$pkg/cli" "$out/h.exe" @()
Compile "$pkg/tests" "$out/tests.exe" @('-build-mode:test', '-define:ODIN_TEST_THREADS=4', '-define:ODIN_TEST_FANCY=false')
$ErrorActionPreference = 'Continue' # the test runner writes its log to stderr
$t = & "$out/tests.exe" 2>&1 | Out-String
$passed = $LASTEXITCODE -eq 0; $ErrorActionPreference = 'Stop'
Need ($passed -and $t -match 'Finished (\d+) tests') "unit tests`n$t"; $units = [int]$Matches[1]; Write-Host "UNIT_TESTS=$units"
$practice = (& "$out/h.exe" practice) -join "`n"; [IO.File]::WriteAllText("$out/run/practice.txt", "$practice`n")
& "$out/h.exe" judge "$out/run/lives.csv"; Need ($LASTEXITCODE -eq 0) 'judge'
& "$out/h.exe" join "$out/run/joined.csv"; Need ($LASTEXITCODE -eq 0) 'join'
& "$out/h.exe" transfer "$out/run/transfer.csv"; Need ($LASTEXITCODE -eq 0) 'transfer'
foreach ($f in $results) { Need ((Sha "$out/run/$f") -eq (Sha "$pkg/receipts/$f")) "$f has changed" }
Write-Host 'RESULTS as sealed'
$tables = (& python -I -B "$pkg/oracles/tables.py" "$pkg/receipts") -join "`n"; Need ($LASTEXITCODE -eq 0) 'tables'
[IO.File]::WriteAllText("$pkg/receipts/tables.txt", "$tables`n")
$jobs = 0..5 | ForEach-Object { Start-Job -ArgumentList $pkg, $_ { param($pkg, $i) $f, $seed = @(@('lives.csv', 27000000), @('joined.csv', 32000000))[$i % 2]
    & node "$pkg/oracles/page_replay.js" "$pkg/demo/harmonia-2.html" "$pkg/receipts/$f" 1 "$([math]::Floor($i / 2))/3" $seed; "EXIT $LASTEXITCODE" } }
$replayed = 0
foreach ($j in $jobs) { $o = "$(Receive-Job -Wait $j)"; Need ($o -match 'lives (\d+) differences 0 EXIT 0') "page replay: $o"; $replayed += [int]$Matches[1] }
Write-Host "PAGE_REPLAY lives=$replayed differences=0"
& python -I -B "$pkg/trials/planted_faults.py" $pkg "$out/mutants" "$pkg/receipts/faults.json" | Write-Host; Need ($LASTEXITCODE -eq 0) 'planted faults'
$faults = Get-Content -Raw "$pkg/receipts/faults.json" | ConvertFrom-Json
$hashes = [ordered]@{}; foreach ($r in $results) { $hashes[$r] = Sha "$pkg/receipts/$r" }
[ordered]@{
  study = 'harmonia-a002'; authority = 'proposed'; decision = 'HOLD'; review = 'AI only'
  results_sha256 = $hashes; same_results_again = $true; unit_tests = $units; page_lives_replayed = $replayed; page_differences = 0
  planted_faults = $faults.planted; caught = $faults.caught; binary_sha256 = (Sha "$out/h.exe"); compiler = "$(odin version)"; build_seconds = [math]::Round($clock.Elapsed.TotalSeconds)
} | ConvertTo-Json -Depth 5 | ForEach-Object { [IO.File]::WriteAllText("$pkg/HARMONIA-A002-RECEIPT.json", ($_ -replace "`r", '') + "`n") }
[IO.File]::WriteAllText($manifest, ((Files | ForEach-Object { "$(Sha "$pkg/$_")  $_" }) -join "`n") + "`n"); Compare-Manifest
Write-Host "HARMONIA_A002_COMPLETE seconds=$([math]::Round($clock.Elapsed.TotalSeconds))"
