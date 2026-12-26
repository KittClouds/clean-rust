# Builds and checks the L01 bank life cycle (TIDEMARK). Everything it makes goes to C:\orraea-odin-target\holotheca\l01.
#   .\build-l01.ps1            everything; stops at the first failure and writes GATE-RECEIPT.json and SOURCE-MANIFEST.json
#   .\build-l01.ps1 -SkipSlow  leaves out the timings and the planted bugs, and writes no receipt
param([switch]$SkipSlow)
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$l00 = Split-Path $pkg
$out = "C:\orraea-odin-target\holotheca\l01"
$utf8 = New-Object Text.UTF8Encoding $false
$flags = "-o:speed", "-microarch:native", "-vet", "-warnings-as-errors"
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Stop-If([bool]$bad, [string]$why) { if ($bad) { Write-Host "FAILED: $why"; exit 1 } }
function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Write-Json([string]$path, $value) { [IO.File]::WriteAllText($path, (($value | ConvertTo-Json -Depth 8) -replace "`r`n", "`n") + "`n", $utf8) }
function Read-Json([string]$path) { [IO.File]::ReadAllText($path) | ConvertFrom-Json }
$code = "tidemark", "standin", "tests", "cli", "bench", "oracles", "SEMANTICS.md", "build-l01.ps1"
function Get-Listing {
    $files = foreach ($p in $code) { Get-ChildItem -File -Recurse -LiteralPath "$pkg\$p" | Where-Object { $_.FullName -notmatch '__pycache__' } }
    @($files | ForEach-Object { [ordered]@{ path = $_.FullName.Substring($pkg.Length + 1).Replace('\', '/'); bytes = $_.Length; sha256 = Get-Sha $_.FullName } } | Sort-Object { $_.path })
}
function Get-SourceRoot { $t = (Get-Listing | ForEach-Object { "$($_.sha256) $($_.path)`n" }) -join ""; $s = [Security.Cryptography.SHA256]::Create(); -join ($s.ComputeHash($utf8.GetBytes($t)) | ForEach-Object { $_.ToString("x2") }) }

$clock = [Diagnostics.Stopwatch]::StartNew()
$source = Get-SourceRoot
Write-Host "=== L00 IS UNTOUCHED ==="
$manifest = Read-Json "$l00\SOURCE-MANIFEST.json"
foreach ($f in $manifest.files) { Stop-If ((Get-Sha "$l00\$($f.path)") -ne $f.sha256) "L00 file changed: $($f.path)" }
$seal = Get-Sha "$l00\checkpoints\l00-a001\SEAL.json"
Stop-If ($seal -ne (Read-Json "$l00\ARTIFACT-MANIFEST.json").seal_sha256) "the L00 seal changed"
foreach ($f in (Read-Json "$l00\checkpoints\l00-a001\SEAL.json").files) { Stop-If ((Get-Sha "$l00\checkpoints\l00-a001\$($f.path)") -ne $f.sha256) "sealed file changed: $($f.path)" }
Write-Host "$($manifest.files.Count) source files and the seal match"

Write-Host "=== BUILD AND HYGIENE ==="
odin build "$pkg\cli" $flags "-out:$out\tidemark.exe"; Stop-If ($LASTEXITCODE -ne 0) "build"
odin build "$pkg\cli" $flags -build-mode:asm "-out:$out\cli.asm"; Stop-If ($LASTEXITCODE -ne 0) "assembly"
$hygiene = python -B "$pkg\oracles\hygiene.py" $pkg "$out\cli.asm"; $hygiene | Write-Host; Stop-If ($LASTEXITCODE -ne 0) "hygiene"
Write-Host "=== NATIVE TESTS ==="
odin build "$pkg\tests" -build-mode:test $flags "-out:$out\l01_test.exe"; Stop-If ($LASTEXITCODE -ne 0) "test build"
$ErrorActionPreference = "Continue" # the test runner reports on the error stream
$tests = & "$out\l01_test.exe" 2>&1 | ForEach-Object { "$_" }; $code_tests = $LASTEXITCODE
$ErrorActionPreference = "Stop"
$summary = @($tests | Where-Object { $_ -match "Finished \d+ tests" })[-1]
if ($code_tests -ne 0) { $tests | Write-Host }
Stop-If ($code_tests -ne 0) "tests"; Write-Host $summary
Write-Host "=== PYTHON CHECK ==="
$check = python -B "$pkg\oracles\check_tidemark.py" "$out\tidemark.exe" "$out\check" 400 2500; $check | Write-Host; Stop-If ($LASTEXITCODE -ne 0) "python check"
if ($SkipSlow) { Write-Host "L01_CHECKED_WITHOUT_SLOW_PARTS source=$source"; exit 0 }

Write-Host "=== TIMINGS ==="
odin build "$pkg\bench" $flags "-out:$out\bench.exe"; Stop-If ($LASTEXITCODE -ne 0) "benchmark build"
python -B "$pkg\oracles\repeat.py" "$out\bench.exe" "$out\bench" "$out\BENCH.json"; Stop-If ($LASTEXITCODE -ne 0) "timings"
Write-Host "=== PLANTED BUGS ==="
python -B "$pkg\oracles\mutants.py" $pkg "$out\mutants" 7; Stop-If ($LASTEXITCODE -ne 0) "a planted bug went unnoticed"
$m = Read-Json "$out\mutants\MUTANTS.json"
Stop-If ((Get-SourceRoot) -ne $source) "the source changed during the run"

Write-Json "$pkg\SOURCE-MANIFEST.json" ([ordered]@{ package = "HOLOTHECA-L01-LIFECYCLE-A001"; source_root = $source; files = Get-Listing })
Write-Json "$pkg\GATE-RECEIPT.json" ([ordered]@{
    package = "HOLOTHECA-L01-LIFECYCLE-A001"; authority = "proposed"; decision = "HOLD"; review = "ai_only"
    source_root = $source; l00_seal = $seal; l00_source_root = $manifest.source_root; odin = "$(odin version)"
    hygiene = @($hygiene)[-1] | ConvertFrom-Json
    native_tests = "$summary".Trim(); python_check = @($check)[-1]
    planted_bugs = [ordered]@{ planted = $m.planted; caught = $m.caught; control_clean = $m.control_clean }
    timings = (Read-Json "$out\BENCH.json").median
    not_covered = "no HOLO maker has been plugged in; banks are not kept on disk; one thread only"
    wall_seconds = [math]::Round($clock.Elapsed.TotalSeconds)
})
Write-Host "L01_VERIFIED source=$source seconds=$([math]::Round($clock.Elapsed.TotalSeconds))"
