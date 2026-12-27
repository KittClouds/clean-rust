# Builds, tests, verifies and checks the manifest of harmonia-friends-a001.
# -VerifyManifest only compares files on disk with HARMONIA-FRIENDS-A001-MANIFEST.sha256.
param([switch]$VerifyManifest, [switch]$FullJudge)
$ErrorActionPreference = 'Stop'
$pkg = $PSScriptRoot -replace '\\', '/'
$house = Split-Path $PSScriptRoot
$out = 'C:/orraea-odin-target/harmonia-friends-a001'
$manifest = "$pkg/HARMONIA-FRIENDS-A001-MANIFEST.sha256"
$own = @('HARMONIA-FRIENDS-A001-MANIFEST.sha256', 'WORKBENCH-RECEIPT.json')
$flags = @('-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized',
           '-vet-packages:main,harmonia_friends,friends_test', '-warnings-as-errors',
           "-collection:kitsune=$house/kitsune-fst/src")

function Sha($f) { (Get-FileHash -Algorithm SHA256 $f).Hash.ToLower() }
function Need($ok, $what) { if (-not $ok) { Write-Host "FAILED: $what"; exit 1 } }
function Files {
  Get-ChildItem -Recurse -File $pkg |
    Where-Object { $_.Name -notin $own -and $_.FullName -notmatch '__pycache__' } |
    ForEach-Object { ($_.FullName -replace '\\', '/').Substring($pkg.Length + 1) } |
    Sort-Object
}
function Compare-Manifest {
  Need (Test-Path $manifest) "missing manifest $manifest"
  $lines = [IO.File]::ReadAllLines($manifest)
  foreach ($l in $lines) {
    $h, $f = $l -split '  ', 2
    Need ((Test-Path "$pkg/$f") -and (Sha "$pkg/$f") -eq $h) "changed: $f"
  }
  Need ($lines.Count -eq @(Files).Count) 'file count mismatch against manifest'
  Write-Host "MANIFEST files=$($lines.Count) mismatches=0"
}

if ($VerifyManifest) { Compare-Manifest; exit 0 }

$clock = [Diagnostics.Stopwatch]::StartNew()
New-Item -ItemType Directory -Force "$out" | Out-Null

# Sealed pre-wiring worlds fingerprint check
Need ("$(Sha "$pkg/cli/worlds.odin") *cli/worlds.odin" -eq [IO.File]::ReadAllText("$pkg/receipts/worlds-before-her-friends.sha256").Trim()) `
  'cli/worlds.odin does not match receipts/worlds-before-her-friends.sha256'

# Static float / foreign-import hygiene scan (strip // comments first)
foreach ($f in Get-ChildItem "$pkg/src/*.odin") {
  $code = ([IO.File]::ReadAllLines($f.FullName) | ForEach-Object { $_ -replace '//.*$', '' }) -join "`n"
  Need (-not ($code -match '\bf(16|32|64)\b')) "float type found in $($f.Name)"
  Need (-not ($code -match '\bdo\b')) "do keyword found in $($f.Name)"
  Need (-not ($code -match 'import "\.\./\.\./(?!harmonia/src|harmonia-invents-a001/src|ferryman/src|prismatic/src)')) "unexpected import in $($f.Name)"
}
Write-Host 'STATIC_SCAN_OK=true'

odin build "$pkg/cli" @flags "-out:$out/hf.exe"
Need ($LASTEXITCODE -eq 0) 'build cli'
odin build "$pkg/tests" @flags '-build-mode:test' '-define:ODIN_TEST_THREADS=4' '-define:ODIN_TEST_FANCY=false' "-out:$out/tests.exe"
Need ($LASTEXITCODE -eq 0) 'build tests'

$ErrorActionPreference = 'Continue'
$t = & "$out/tests.exe" 2>&1 | Out-String
$passed = $LASTEXITCODE -eq 0
$ErrorActionPreference = 'Stop'
Need ($passed -and $t -match 'Finished (\d+) tests') "unit tests`n$t"
Write-Host "UNIT_TESTS=$($Matches[1])"

& "$out/hf.exe" practice 4 > "$out/practice_verify.txt"
Need ($LASTEXITCODE -eq 0) 'practice 4'
if (Test-Path "$pkg/receipts/practice.txt") {
  Need ((Sha "$out/practice_verify.txt") -eq (Sha "$pkg/receipts/practice.txt")) 'practice.txt drifted'
  Write-Host 'PRACTICE_MATCHES_SEALED=true'
}

if ($FullJudge) {
  & "$out/hf.exe" judge "$out/lives_verify.csv" 4
  Need ($LASTEXITCODE -eq 0) 'judge 4'
  Need ((Sha "$out/lives_verify.csv") -eq (Sha "$pkg/receipts/lives.csv")) 'lives.csv drifted'
  Write-Host 'LIVES_MATCHES_SEALED=true'
}

if (Test-Path "$pkg/receipts/lives.csv") {
  python -I -B "$pkg/oracles/tables.py" "$pkg/receipts/lives.csv" > "$out/tables_verify.txt"
  Need ($LASTEXITCODE -eq 0) 'oracles/tables.py'
}

Write-Host "HARMONIA_FRIENDS_A001_VERIFY_OK seconds=$([math]::Round($clock.Elapsed.TotalSeconds))"
