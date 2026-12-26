# Builds and checks HOLOTHECA L00. Everything it makes goes to C:\orraea-odin-target\holotheca\l00.
#   .\build-l00.ps1            tests, damage, Python verifier, benchmarks, planted bugs; stops at the first failure
#   .\build-l00.ps1 -SkipSlow  leaves out the benchmarks and the planted bugs
#   .\build-l00.ps1 -Seal      runs nothing: turns the last complete run into receipts and checkpoints\l00-a001 (once only)
param([switch]$SkipSlow, [switch]$Seal)
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\holotheca\l00"
$run = "$out\RUN.json"
$utf8 = New-Object Text.UTF8Encoding $false
$flags = "-o:speed", "-microarch:native", "-vet", "-warnings-as-errors"
New-Item -ItemType Directory -Force -Path "$out\asm" | Out-Null

function Stop-If([bool]$bad, [string]$why) { if ($bad) { Write-Host "FAILED: $why"; exit 1 } }
function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Write-Json([string]$path, $value) { [IO.File]::WriteAllText($path, (($value | ConvertTo-Json -Depth 8) -replace "`r`n", "`n") + "`n", $utf8) }
function Read-Json([string]$path) { [IO.File]::ReadAllText($path) | ConvertFrom-Json }
# Hash, size and path of files, sorted by path, relative to a folder.
function Get-Listing([string]$root, [string[]]$parts) {
    $files = foreach ($p in $parts) { Get-ChildItem -File -Recurse -LiteralPath "$root\$p" | Where-Object { $_.FullName -notmatch '__pycache__' } }
    @($files | ForEach-Object { [ordered]@{ path = $_.FullName.Substring($root.Length + 1).Replace('\', '/'); bytes = $_.Length; sha256 = Get-Sha $_.FullName } } | Sort-Object { $_.path })
}
$code = "src", "cli", "tests", "benchmarks", "oracles", "fixtures", "build-l00.ps1"
# One hash over every source file, so a result can say exactly which source it belongs to.
function Get-SourceRoot { $t = (Get-Listing $pkg $code | ForEach-Object { "$($_.sha256) $($_.path)`n" }) -join ""; $s = [Security.Cryptography.SHA256]::Create(); -join ($s.ComputeHash($utf8.GetBytes($t)) | ForEach-Object { $_.ToString("x2") }) }

if (-not $Seal) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $source = Get-SourceRoot
    if (Test-Path $run) { Remove-Item $run }
    Write-Host "=== BUILD AND HYGIENE ==="
    odin build "$pkg\cli" $flags "-out:$out\holotheca.exe"; Stop-If ($LASTEXITCODE -ne 0) "build"
    odin build "$pkg\cli" $flags -build-mode:asm "-out:$out\asm\cli.asm"; Stop-If ($LASTEXITCODE -ne 0) "assembly"
    $hygiene = python -B "$pkg\oracles\hygiene.py" $pkg "$out\asm\cli.asm"; $hygiene | Write-Host; Stop-If ($LASTEXITCODE -ne 0) "hygiene"
    Write-Host "=== NATIVE TESTS ==="
    odin test "$pkg\tests" $flags "-out:$out\holotheca_test.exe"; Stop-If ($LASTEXITCODE -ne 0) "tests"
    Write-Host "=== DAMAGE SWEEP ==="
    $damage = & "$out\holotheca.exe" damage "$out\damage"; $damage | Write-Host; Stop-If ($LASTEXITCODE -ne 0) "damage sweep"
    Write-Host "=== SAME TRACE, SAME FILES ==="
    $hashes = foreach ($r in "same1", "same2") {
        if (Test-Path "$out\$r") { Remove-Item -Recurse "$out\$r" }
        $null = & "$out\holotheca.exe" trace "$out\$r" "$pkg\fixtures\stale-and-complete.trace"
        Stop-If ($LASTEXITCODE -ne 0) "trace"
        "$(Get-Sha "$out\$r\snapshot.holo") $(Get-Sha "$out\$r\journal.holo")"
    }
    Stop-If ($hashes[0] -ne $hashes[1]) "two runs of one trace left different files"
    Write-Host "=== PYTHON VERIFIER ==="
    $oracle = python -B "$pkg\oracles\verify_l00.py" "$out\holotheca.exe" "$out\oracle"; $oracle | Write-Host; Stop-If ($LASTEXITCODE -ne 0) "python verifier"
    $result = [ordered]@{ source_root = $source; odin = (odin version); hygiene = @($hygiene)[-1] | ConvertFrom-Json; damage = $damage; verifier = @($oracle)[-1]; complete = $false }
    if (-not $SkipSlow) {
        Write-Host "=== BENCHMARKS ==="
        odin build "$pkg\benchmarks" $flags "-out:$out\holotheca_bench.exe"; Stop-If ($LASTEXITCODE -ne 0) "benchmark build"
        python -B "$pkg\benchmarks\repeat.py" "$out\holotheca_bench.exe" "$out\bench" "$out\BENCH.json"; Stop-If ($LASTEXITCODE -ne 0) "benchmarks"
        Write-Host "=== PLANTED BUGS ==="
        python -B "$pkg\oracles\mutants.py" $pkg "$out\mutants" 6; Stop-If ($LASTEXITCODE -ne 0) "a planted bug went unnoticed"
        $m = Read-Json "$out\mutants\MUTANTS.json"
        Stop-If (-not $m.complete) "not every planted bug was tried"
        $result["planted_bugs"] = [ordered]@{ planted = $m.planted; caught = $m.caught; control_clean = $m.control_clean }
        $result.complete = $true
    }
    Stop-If ((Get-SourceRoot) -ne $source) "the source changed during the run"
    $result["wall_seconds"] = [math]::Round($clock.Elapsed.TotalSeconds)
    Write-Json $run $result
    Write-Host "L00_VERIFIED source=$source seconds=$($result.wall_seconds) complete=$($result.complete)"
    exit 0
}

# ---- seal
$box = "$pkg\checkpoints\l00-a001"
Stop-If (Test-Path "$box\SEAL.json") "checkpoints\l00-a001 is already sealed; it is never written again"
Stop-If (-not (Test-Path $run)) "there is no finished run to seal"
$r = Read-Json $run
Stop-If (-not $r.complete) "the last run was not complete"
Stop-If ($r.source_root -ne (Get-SourceRoot)) "the source is not the one the last run checked"
$oracle = Read-Json "$out\oracle\ORACLE.json"
Stop-If ($oracle.failures.Count -ne 0) "the verifier has failures"
$gates = [ordered]@{
    "L00-G01" = "clean build with -vet and warnings as errors; $($r.hygiene.files) files and $($r.hygiene.procedures_checked) compiled procedures without floats, divides or do"
    "L00-G02" = "records_match_map, colliding_keys; record operations in every verifier trace"
    "L00-G03" = "graph_matches_map, falling_keys (three-level trees); FORWARD and REVERSE in every verifier trace"
    "L00-G04" = "populations all_keys_collide, few_hash_bits, churn, bad_arguments; rolled_back_ids_stay_dead"
    "L00-G05" = "out_of_room, snapshots_hold_still, failed_write_commits_nothing; population rollback_heavy"
    "L00-G06" = "$($oracle.operations) operations in $($oracle.traces.Count) traces, $($oracle.digests_compared) state digests, 0 differences"
    "L00-G07" = "every_fault_is_named, rebuild_repairs, right_is_not_complete; VERIFY in every trace"
    "L00-G08" = "reopens_and_goes_on; population restart_heavy; Python reads the files without the engine"
    "L00-G09" = "damage sweep 0 wrong; $(($oracle.checks.PSObject.Properties | Measure-Object -Property Value -Sum).Sum) recovery checks; $($oracle.killed_told_found.Count) kills during commits"
    "L00-G10" = "BENCH.json: 10,000 to 1,000,000 associations in four shapes, against two baselines; medians of three runs"
    "L00-G11" = "checkpoints/l00-a001: source, receipts and a database, with hashes"
}
$receipt = [ordered]@{
    package = "HOLOTHECA-L00-A001"; authority = "proposed"; decision = "HOLD"; review = "ai_only"
    source_root = $r.source_root; odin = $r.odin
    gates = [ordered]@{}
    planted_bugs = $r.planted_bugs; damage = $r.damage; verifier = $r.verifier; wall_seconds = $r.wall_seconds
    not_covered = "power loss, and memory or disk faults that repeat the right checksum"
}
foreach ($g in $gates.Keys) { $receipt.gates[$g] = [ordered]@{ result = "PASS"; evidence = $gates[$g] } }
Write-Json "$pkg\GATE-RECEIPT.json" $receipt
Write-Json "$pkg\SOURCE-MANIFEST.json" ([ordered]@{ package = "HOLOTHECA-L00-A001"; source_root = $r.source_root; files = Get-Listing $pkg $code })

New-Item -ItemType Directory -Force -Path "$box\evidence" | Out-Null
foreach ($c in $code) { Copy-Item -Recurse -LiteralPath "$pkg\$c" -Destination "$box\$c" }
Get-ChildItem -Recurse -Directory -LiteralPath $box -Filter "__pycache__" | Remove-Item -Recurse
$papers = "ARCHITECTURE.md", "DISCOVERIES.md", "PARITY.md", "FRONTIER.md", "RESULTS.md", "LIMITS.json", "GATE-RECEIPT.json", "SOURCE-MANIFEST.json"
foreach ($f in $papers) { Copy-Item -LiteralPath "$pkg\$f" -Destination "$box\$f" }
Copy-Item "$out\oracle\ORACLE.json", "$out\BENCH.json", "$out\mutants\MUTANTS.json", $run -Destination "$box\evidence"
# A small database written by this version. Later layers must still open it and find this digest.
if (Test-Path "$out\state") { Remove-Item -Recurse "$out\state" }
$digest = & "$out\holotheca.exe" trace "$out\state" "$pkg\fixtures\stale-and-complete.trace" | Select-Object -Last 2 | Select-Object -First 1
New-Item -ItemType Directory -Force -Path "$box\state" | Out-Null
Copy-Item "$out\state\snapshot.holo", "$out\state\journal.holo" -Destination "$box\state"
$files = Get-Listing $box (Get-ChildItem -LiteralPath $box | ForEach-Object Name)
Write-Json "$box\SEAL.json" ([ordered]@{ checkpoint = "HOLOTHECA-L00-A001"; authority = "proposed"; decision = "HOLD"; source_root = $r.source_root; state_digest = "$digest".Split(" ")[-1]; files = $files })
Write-Json "$pkg\ARTIFACT-MANIFEST.json" ([ordered]@{ package = "HOLOTHECA-L00-A001"; checkpoint = "checkpoints/l00-a001"; seal_sha256 = Get-Sha "$box\SEAL.json"; files = Get-Listing $pkg (@($code) + $papers) })
$bad = 0
foreach ($f in (Read-Json "$box\SEAL.json").files) { if ((Get-Sha "$box\$($f.path)") -ne $f.sha256) { $bad++ } }
Stop-If ($bad -ne 0) "the sealed copy does not match its manifest"
Write-Host "L00_SEALED files=$($files.Count) seal=$(Get-Sha "$box\SEAL.json")"
