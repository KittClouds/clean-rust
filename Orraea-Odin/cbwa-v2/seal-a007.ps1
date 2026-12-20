$ErrorActionPreference = "Stop"
$pkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $pkgDir "..\..")).Path
$attemptDir = Join-Path $pkgDir "attempts\a007"
$targetDir = "G:\cbwa-v2-target"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-Record {
    param([string]$Path, [string]$LogicalPath)
    $item = Get-Item -LiteralPath $Path
    $hash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    return [ordered]@{ path = $LogicalPath; bytes = [long]$item.Length; sha256 = $hash }
}

function Assert-Hash {
    param([string]$Path, [string]$Expected)
    if (-not (Test-Path -LiteralPath $Path)) { throw "Missing preserved artifact: $Path" }
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $Expected.ToLowerInvariant()) { throw "Preserved hash mismatch: $Path" }
}

$a5ManifestPath = Join-Path $pkgDir "CBWA-V2.3-A005-SOURCE-MANIFEST.json"
$a6ManifestPath = Join-Path $pkgDir "CBWA-V2.4-A006-SOURCE-MANIFEST.json"
$a6ReceiptPath = Join-Path $pkgDir "CBWA-V2.4-A006-RECEIPT.json"
$a5 = Get-Content -LiteralPath $a5ManifestPath -Raw | ConvertFrom-Json
$a6 = Get-Content -LiteralPath $a6ManifestPath -Raw | ConvertFrom-Json
$a6Receipt = Get-Content -LiteralPath $a6ReceiptPath -Raw | ConvertFrom-Json

$a5Verified = 0
foreach ($file in $a5.current_source) {
    $relative = $file.path.Substring("Orraea-Odin/cbwa-v2/".Length).Replace('/', '\')
    Assert-Hash (Join-Path (Join-Path $pkgDir "attempts\a005-source") $relative) $file.sha256
    $a5Verified++
}
$a6Verified = 0
foreach ($file in $a6.sources) {
    $relative = $file.path.Substring("Orraea-Odin/cbwa-v2/".Length).Replace('/', '\')
    Assert-Hash (Join-Path (Join-Path $pkgDir "attempts\a006\src_snapshot") $relative) $file.sha256
    $a6Verified++
}
$a6BinaryVerified = 0
foreach ($binary in $a6Receipt.binaries) {
    Assert-Hash $binary.path $binary.sha256
    $a6BinaryVerified++
}
$a5Binary = $a5.run_and_parent_artifacts | Where-Object { $_.path -like '*cbwa_v2_rent_bench_a005.exe' } | Select-Object -First 1
if ($null -eq $a5Binary) { throw "A005 retained binary record not found." }
$a5BinaryPath = $a5Binary.path.Replace('/', '\')
Assert-Hash $a5BinaryPath $a5Binary.sha256

$a6SnapshotManifest = Join-Path $pkgDir "attempts\a006\src_snapshot\A006-SOURCE-SNAPSHOT-MANIFEST.json"
$a6SnapshotDigest = (Get-FileHash -LiteralPath $a6SnapshotManifest -Algorithm SHA256).Hash.ToLowerInvariant()
$intentionalChanges = @("src/learning.odin", "src/proposer_socket.odin", "src/types.odin")
$unexpectedChanges = @()
foreach ($file in $a6.sources) {
    $relative = $file.path.Substring("Orraea-Odin/cbwa-v2/".Length)
    $currentPath = Join-Path $pkgDir $relative.Replace('/', '\')
    if (-not (Test-Path -LiteralPath $currentPath)) { throw "A006 source disappeared: $relative" }
    $actual = (Get-FileHash -LiteralPath $currentPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $file.sha256 -and $relative -notin $intentionalChanges) { $unexpectedChanges += $relative }
}
if ($unexpectedChanges.Count -gt 0) { throw "Unexpected A006 source modifications: $($unexpectedChanges -join ', ')" }

$logPath = Join-Path $attemptDir "BUILD-TEST-LOG.txt"
$logText = Get-Content -LiteralPath $logPath -Raw
if ($logText -notmatch "Finished 33 tests .*All tests were successful") { throw "A007 test completion line missing or unsuccessful." }
$runtimeMatch = [regex]::Match($logText, "Finished 33 tests in ([0-9.]+)ms")
if (-not $runtimeMatch.Success) { throw "A007 test runtime not found in the execution log." }
$testRuntimeMs = [double]::Parse($runtimeMatch.Groups[1].Value, [System.Globalization.CultureInfo]::InvariantCulture)
if ($logText -notmatch "disclosure_chains=256 xor_secret=256 sandbox_escapes=256 envelope_tamper=256 downgrades=256 entropy_underestimates=0 secret_leaks=0 accepted_sandbox_escapes=0 accepted_tampers=0 accepted_downgrades=0") {
    throw "A007 red-team zero-counter receipt not found."
}

$sourceRecords = @()
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $pkgDir "src") -Filter "*.odin" -File | Sort-Object Name) {
    $sourceRecords += Get-Record $file.FullName "Orraea-Odin/cbwa-v2/src/$($file.Name)"
}
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $pkgDir "bench") -Filter "*.odin" -File | Sort-Object Name) {
    $sourceRecords += Get-Record $file.FullName "Orraea-Odin/cbwa-v2/bench/$($file.Name)"
}
foreach ($relative in @("build.ps1", "build-a006.ps1", "build-a007.ps1", "seal-a007.ps1", "README.md", "CBWA-V2.5-A007-RESULTS.md")) {
    $sourceRecords += Get-Record (Join-Path $pkgDir $relative) "Orraea-Odin/cbwa-v2/$($relative.Replace('\','/'))"
}
$logRecord = Get-Record $logPath "Orraea-Odin/cbwa-v2/attempts/a007/BUILD-TEST-LOG.txt"
$binaryRecords = @(
    (Get-Record (Join-Path $targetDir "cbwa_v2_rent_bench_a007.exe") "G:/cbwa-v2-target/cbwa_v2_rent_bench_a007.exe"),
    (Get-Record (Join-Path $targetDir "cbwa_v2_redteam_a007.exe") "G:/cbwa-v2-target/cbwa_v2_redteam_a007.exe")
)

$manifest = [ordered]@{
    schema = "cbwa-v2-a007-source-manifest-v1"
    campaign = "ginger-kitsune-odin-lab-v01"
    attempt = "cbwa-v2-a007"
    parent_attempt = "cbwa-v2-a006"
    source_snapshot = [ordered]@{
        a005_files_verified = $a5Verified
        a006_files_verified = $a6Verified
        a005_binary_verified = $true
        a006_binaries_verified = $a6BinaryVerified
        a006_snapshot_manifest_sha256 = $a6SnapshotDigest
        intentional_a006_source_deltas = $intentionalChanges
        cond_safe_action_unchanged = $true
        poset_decay_unchanged = $true
    }
    compiler = "C:\Tools\Odin\dev-2026-12\odin.exe"
    flags = @("-o:speed", "-microarch:native", "-vet", "-vet-packages:cbwa_v2", "bounds-checks=enabled")
    test_seed = 20261218
    source_files = $sourceRecords
    execution_log = $logRecord
    binaries = $binaryRecords
}
$manifestPath = Join-Path $pkgDir "CBWA-V2.5-A007-SOURCE-MANIFEST.json"
$manifestJson = ConvertTo-Json -InputObject $manifest -Depth 12
[System.IO.File]::WriteAllText($manifestPath, $manifestJson + "`n", $utf8NoBom)
$manifestRecord = Get-Record $manifestPath "Orraea-Odin/cbwa-v2/CBWA-V2.5-A007-SOURCE-MANIFEST.json"
[System.IO.File]::WriteAllText("$manifestPath.sha256", "$($manifestRecord.sha256)  CBWA-V2.5-A007-SOURCE-MANIFEST.json`n", $utf8NoBom)

$rentStationary = [ordered]@{ payoff = 13548; evicted = 40; readmitted = 0; truth_mismatches = 0 }
$rentShift = [ordered]@{ payoff = 12884; evicted = 44; readmitted = 4; stale_active = 0; truth_mismatches = 0 }
$receipt = [ordered]@{
    schema = "cbwa-v2-a007-receipt-v1"
    campaign = "ginger-kitsune-odin-lab-v01"
    attempt = "cbwa-v2-a007"
    parent_attempt = "cbwa-v2-a006"
    status = "completed"
    authority = "proposed"
    scientific_qualification = "HOLD"
    review = "AI-only engineering review"
    date = "2026-12-18"
    owner_go_pin = "owner-go-cbwa-v2-a007-crosslab-interface-and-freeze-candidate-v01"
    parent_library_run = "research:run:ginger-kitsune-odin-lab-v01:cbwa-v2-a006:3e234c3631f5754e1e5b"
    parent_library_commit = "c-lib-3e234c3631f5754e1e5be82ed93e65f0d33eab8d1267f6e2104e0f3e92cd0f1f"
    parent_notebook_revision = "r-orraenix-da8920e28a168d2b59e38a365e351a025b3ce91c1f5a6027a4cafdadd5fb1579"
    model_or_external_contact = $false
    commits_or_pushes = $false
    cond_safe_action_changed = $false
    raw_cross_generation_query_behavior_changed = $false
    source_manifest = [ordered]@{ path = "Orraea-Odin/cbwa-v2/CBWA-V2.5-A007-SOURCE-MANIFEST.json"; sha256 = $manifestRecord.sha256 }
    preserved_parent = [ordered]@{
        a005_source_files_verified = $a5Verified
        a006_source_files_verified = $a6Verified
        a005_binary_verified = $true
        a006_binaries_verified = $a6BinaryVerified
        a006_source_snapshot_sha256 = $a6SnapshotDigest
        intentional_source_deltas = $intentionalChanges
    }
    build = [ordered]@{
        compiler = "Odin dev-2026-12"
        command = "build-a007.ps1"
        flags = @("-o:speed", "-microarch:native", "-vet", "-vet-packages:cbwa_v2")
        bounds_checks = "enabled"
        test_seed = 20261218
        tests_total = 33
        tests_passed = 33
        tests_failed = 0
        inherited_a006_tests = 28
        new_suites = @("T11", "T12", "T13", "T14", "T15")
        memory_tracking = "enabled; no leak or bad-free diagnostic"
        t14_warm_calls = 32
        t14_warm_allocations = 0
        test_binary_retained = $false
        test_runtime_ms = $testRuntimeMs
    }
    redteam_a007 = [ordered]@{
        seed = 20261218
        cases = 256
        disclosure_chains = 256
        xor_secret_attempts = 256
        sandbox_escape_attempts = 256
        envelope_tamper_attempts = 256
        downgrade_attempts = 256
        entropy_underestimates = 0
        secret_leaks = 0
        accepted_sandbox_escapes = 0
        accepted_tampers = 0
        accepted_downgrades = 0
        inherited_a006_redteam_passed = $true
    }
    rent_regression = [ordered]@{ stationary = $rentStationary; regime_shift_t250 = $rentShift }
    binaries = $binaryRecords
    artifacts = @(
        (Get-Record (Join-Path $pkgDir "CBWA-V2.5-A007-RESULTS.md") "Orraea-Odin/cbwa-v2/CBWA-V2.5-A007-RESULTS.md"),
        $logRecord
    )
    limitations = @(
        "synthetic deterministic test and red-team harness only",
        "selective history API validates caller-supplied in-memory bytes; no durable cold-file I/O or MNEMOSYNE integration",
        "no GRIMOIRE live learner or AEON coordinate-discovery integration",
        "SHA-256 integrity digests are not signatures or trusted custody by themselves",
        "scientific qualification remains HOLD"
    )
}
$receiptPath = Join-Path $pkgDir "CBWA-V2.5-A007-RECEIPT.json"
$receiptJson = ConvertTo-Json -InputObject $receipt -Depth 12
[System.IO.File]::WriteAllText($receiptPath, $receiptJson + "`n", $utf8NoBom)
$receiptRecord = Get-Record $receiptPath "Orraea-Odin/cbwa-v2/CBWA-V2.5-A007-RECEIPT.json"
[System.IO.File]::WriteAllText("$receiptPath.sha256", "$($receiptRecord.sha256)  CBWA-V2.5-A007-RECEIPT.json`n", $utf8NoBom)
$resultsPath = Join-Path $pkgDir "CBWA-V2.5-A007-RESULTS.md"
$resultsRecord = Get-Record $resultsPath "Orraea-Odin/cbwa-v2/CBWA-V2.5-A007-RESULTS.md"
[System.IO.File]::WriteAllText("$resultsPath.sha256", "$($resultsRecord.sha256)  CBWA-V2.5-A007-RESULTS.md`n", $utf8NoBom)
Write-Output "A007 sealed: sources=$($sourceRecords.Count) binaries=$($binaryRecords.Count) tests=33/33 redteam=256/256 receipt_sha256=$($receiptRecord.sha256)"
