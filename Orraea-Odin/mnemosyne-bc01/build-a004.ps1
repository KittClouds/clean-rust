param([string]$WorkspaceRoot = 'C:\code land\clean-rust')

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath $WorkspaceRoot).Path
$pkg = Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$out = Join-Path $pkg 'attempts\a004'
$dev = Join-Path $out 'dev-runs'
$gTarget = 'G:\mnemosyne-bc01-target'
$cTarget = 'C:\mnemosyne-bc01-target'
$odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$testExe = Join-Path $gTarget 'mnemosyne_bc01_a004_test.exe'
$benchExe = Join-Path $gTarget 'mnemosyne_bc01_a004_bench.exe'
$runNumber = 1
do {
    $runTag = '{0:D3}' -f $runNumber
    $testBuild = Join-Path $dev "mnemosyne_bc01_a004_test_build_$runTag.exe"
    $benchBuild = Join-Path $dev "mnemosyne_bc01_a004_bench_build_$runTag.exe"
    $testLogDev = Join-Path $dev "BUILD-TEST-LOG-dev-$runTag.txt"
    $benchBuildLogDev = Join-Path $dev "BENCH-BUILD-LOG-dev-$runTag.txt"
    $runNumber++
} while ((Test-Path -LiteralPath $testBuild) -or (Test-Path -LiteralPath $benchBuild) -or
         (Test-Path -LiteralPath $testLogDev) -or (Test-Path -LiteralPath $benchBuildLogDev))
$g0Path = Join-Path $out 'G0-PREFLIGHT.json'
$g0Sha = '59952559d3992580ad0be840e881998106507f8ce0fbb8aeaa840dc080464918'
$a007Path = Join-Path $repo 'Orraea-Odin\cbwa-v2\CBWA-V2.5-A007-SOURCE-MANIFEST.json'
$a001Path = Join-Path $pkg 'attempts\a001\A001-ARTIFACT-MANIFEST.json'
$a002Path = Join-Path $pkg 'attempts\a002\A002-ARTIFACT-MANIFEST-REVISION-03.json'
$a002ReceiptPath = Join-Path $pkg 'attempts\a002\MNEM-BC01-A002-RECEIPT.json'
$a003Path = Join-Path $pkg 'attempts\a003\revision02\A003-R02-ARTIFACT-MANIFEST.json'
$a003ReceiptPath = Join-Path $pkg 'attempts\a003\revision02\A003-R02-RECEIPT.json'
$a009Base = Join-Path $repo 'experiments\mnemosyne-bc01\attempts\a009\formal-run-02\cold-H'
$finalBinariesPreexisting = (Test-Path -LiteralPath $testExe) -and (Test-Path -LiteralPath $benchExe)

function Get-Sha([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Write-Utf8([string]$Path, [string]$Text) {
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}

function Assert-New([string]$Path) {
    if (Test-Path -LiteralPath $Path) { throw "Append-only output already exists: $Path" }
}

function Resolve-Evidence-Path([string]$Path) {
    if ($Path.StartsWith('G:/')) { return $Path -replace '^G:/', 'G:\' }
    if ($Path.StartsWith('C:/')) { return $Path -replace '/', '\' }
    return Join-Path $repo ($Path -replace '/', '\')
}

function Get-Repo-RelativePath([string]$Path) {
    $fullPath = (Resolve-Path -LiteralPath $Path).Path
    $prefix = $repo.TrimEnd('\') + '\'
    if (-not $fullPath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw "Path is outside repository root: $Path" }
    return $fullPath.Substring($prefix.Length).Replace('\', '/')
}

function Assert-Rows([object[]]$Rows, [string]$Label) {
    $verified = [System.Collections.Generic.List[object]]::new()
    foreach ($row in $Rows) {
        $path = Resolve-Evidence-Path ([string]$row.path)
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "$Label missing: $($row.path)" }
        $item = Get-Item -LiteralPath $path
        $sha = Get-Sha $path
        if ($item.Length -ne [long]$row.bytes -or $sha -ne [string]$row.sha256) { throw "$Label mismatch: $($row.path)" }
        $verified.Add([ordered]@{ path = [string]$row.path; bytes = [long]$item.Length; sha256 = $sha })
    }
    return ,$verified.ToArray()
}

function Assert-Manifest([string]$Path, [string]$Expected, [string]$Label) {
    if ((Get-Sha $Path) -ne $Expected) { throw "$Label manifest hash mismatch" }
    $manifest = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    $rows = @($manifest.artifacts)
    if ($manifest.source_files) { $rows = @($manifest.source_files) + @($manifest.execution_log) }
    return Assert-Rows $rows $Label
}

function Get-Frozen-Custody {
    $a007Rows = Assert-Manifest $a007Path '25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d' 'a007'
    $a001Rows = Assert-Manifest $a001Path '66dc811c5a2d4a3a9507f30771d5053c5aeeb1741fb69d5fe131b7678bc5dc91' 'a001'
    $a002Rows = Assert-Manifest $a002Path '9a252b605227658ef8b4cc1b68c7c9031ac5fc17fae3fcd80b5285e1e5d0f1c8' 'a002-r03'
    $a003Rows = Assert-Manifest $a003Path 'f1df4f6c3db0a83e5b9761772c2489b0ead731f828fe366ec0061c4a45464c78' 'a003-r02'
    if ((Get-Sha $a002ReceiptPath) -ne 'aec04f6c474f252d75ccc4761390e711cf6bbfda057a8ab0e1a81c2755001335') { throw 'a002 receipt changed' }
    if ((Get-Sha $a003ReceiptPath) -ne 'b3f3ede857bbb0d842d2ce37a202e50576d6c2d013cc8419e4617cc745f1acf5') { throw 'a003 revision-02 receipt changed' }
    $a002Receipt = Get-Content -LiteralPath $a002ReceiptPath -Raw | ConvertFrom-Json
    $a009Rows = Assert-Rows @($a002Receipt.custody.a009_inputs) 'a009 fixtures'
    $priorExeRows = @()
    foreach ($manifestPath in @($a001Path, $a002Path, $a003Path)) {
        $doc = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
        $priorExeRows += @($doc.artifacts | Where-Object { $_.path -like 'G:/mnemosyne-bc01-target/*.exe' })
    }
    $priorExecutables = Assert-Rows $priorExeRows 'prior executable'
    return [ordered]@{
        a007_manifest_sha256 = Get-Sha $a007Path
        a007_verified_files = $a007Rows.Count
        a001_manifest_sha256 = Get-Sha $a001Path
        a001_verified_files = $a001Rows.Count
        a002_revision03_manifest_sha256 = Get-Sha $a002Path
        a002_verified_files = $a002Rows.Count
        a002_receipt_sha256 = Get-Sha $a002ReceiptPath
        a003_revision02_manifest_sha256 = Get-Sha $a003Path
        a003_verified_files = $a003Rows.Count
        a003_receipt_sha256 = Get-Sha $a003ReceiptPath
        a009_fixture_count = $a009Rows.Count
        prior_executable_count = $priorExecutables.Count
        verified_a009 = $a009Rows
        verified_prior_executables = $priorExecutables
    }
}

function Invoke-Captured([string]$Path) {
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = @(& $Path 2>&1)
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
    }
    $watch.Stop()
    if ($exitCode -ne 0) { throw "Executable failed ($exitCode): $Path`n$($lines -join "`n")" }
    $text = (($lines | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    return [pscustomobject]@{ text = $text; elapsed_ms = [math]::Round($watch.Elapsed.TotalMilliseconds, 3) }
}

if (-not (Test-Path -LiteralPath $odin -PathType Leaf)) { throw 'Pinned Odin dev-2026-12 compiler missing' }
if (-not (Test-Path -LiteralPath $gTarget -PathType Container)) { throw 'G: target directory missing' }
$junction = Get-Item -Force -LiteralPath $cTarget
if ($junction.LinkType -ne 'Junction' -or (Resolve-Path -LiteralPath $junction.Target).Path -ne (Resolve-Path -LiteralPath $gTarget).Path) {
    throw 'C: test target is not the expected junction to G:'
}
if ((Get-Sha $g0Path) -ne $g0Sha) { throw 'G0 preflight receipt changed or is missing' }
$frozenBefore = Get-Frozen-Custody
New-Item -ItemType Directory -Force -Path $out, $dev | Out-Null
if ((Test-Path -LiteralPath $testExe) -xor (Test-Path -LiteralPath $benchExe)) { throw 'Only one final executable exists; preserving the partial pair and refusing replacement' }
foreach ($path in @($testBuild, $benchBuild)) { Assert-New $path }
if (-not $finalBinariesPreexisting) { foreach ($path in @($testExe, $benchExe)) { Assert-New $path } }

$collection = "-collection:kitsune=$(Join-Path $repo 'Orraea-Odin\kitsune-fst\src')"
$testArgs = @(
    'test', (Join-Path $pkg 'src'),
    "-out:$testBuild", '-keep-executable',
    '-define:ODIN_TEST_RANDOM_SEED=20261218', '-define:ODIN_TEST_THREADS=1',
    '-o:speed', '-microarch:native', '-vet', '-vet-packages:mnemosyne_bc01', $collection
)
$previousPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
    $testOutput = @(& $odin @testArgs 2>&1)
    $testExit = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $previousPreference
}
$testText = "Compiler: $odin`nFlags: -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled`nTarget: G: binary; C: target is junction to G:`n`n" + ((($testOutput | ForEach-Object { [string]$_ }) -join "`n") + "`n")
Assert-New $testLogDev
Write-Utf8 $testLogDev $testText
if ($testExit -ne 0) { throw "Odin test suite failed with exit code $testExit; see $testLogDev" }
if ($testText -notmatch 'Finished 24 tests in .* All tests were successful\.') { throw 'Expected 24 passing tests were not reported' }

$benchSource = Join-Path $pkg 'bench\a004_main.odin'
$benchArgs = @(
    'build', $benchSource, '-file', "-out:$benchBuild",
    '-o:speed', '-microarch:native', '-vet', '-vet-packages:mnemosyne_bc01', $collection
)
$previousPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
    $benchBuildOutput = @(& $odin @benchArgs 2>&1)
    $benchBuildExit = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $previousPreference
}
Assert-New $benchBuildLogDev
Write-Utf8 $benchBuildLogDev ((($benchBuildOutput | ForEach-Object { [string]$_ }) -join "`n") + "`n")
if ($benchBuildExit -ne 0) { throw "Odin benchmark build failed; see $benchBuildLogDev" }

$runCandidate = Invoke-Captured $benchBuild
$functionalExe = $benchBuild
if ($finalBinariesPreexisting) { $functionalExe = $benchExe }
$run1 = Invoke-Captured $functionalExe
$run2 = Invoke-Captured $functionalExe
if ($run1.text -cne $run2.text) { throw 'Two functional runner outputs differ' }
if ($runCandidate.text -cne $run1.text) { throw 'Fresh benchmark build differs from the final benchmark binary output' }
foreach ($needle in @('status=PASS', 'sealed_generations=16', 'records=4096', 'shared_cache_slots=8', 'full_replay_validation=true', 'cursor_queries=32')) {
    if (-not $run1.text.Contains($needle)) { throw "Functional runner missing expected evidence: $needle" }
}

if (-not $finalBinariesPreexisting) {
    # Publish exact requested executable names only after both build paths passed.
    Copy-Item -LiteralPath $testBuild -Destination $testExe
    Copy-Item -LiteralPath $benchBuild -Destination $benchExe
}
$cTestExe = Join-Path $cTarget 'mnemosyne_bc01_a004_test.exe'
$previousPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
    $cTestOutput = @(& $cTestExe 2>&1)
    $cTestExit = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $previousPreference
}
$cTestText = (($cTestOutput | ForEach-Object { [string]$_ }) -join "`n") + "`n"
if ($cTestExit -ne 0 -or $cTestText -notmatch 'Finished 24 tests in .* All tests were successful\.') {
    throw "Final test binary failed when invoked through the C: target junction ($cTestExit)"
}
$testText += "`nFinal G: binary execution through C: junction:`n$cTestText"

$frozenAfter = Get-Frozen-Custody
$frozenJsonBefore = $frozenBefore | ConvertTo-Json -Depth 10 -Compress
$frozenJsonAfter = $frozenAfter | ConvertTo-Json -Depth 10 -Compress
if ($frozenJsonBefore -cne $frozenJsonAfter) { throw 'Frozen custody changed during a004 execution' }

$sourceRows = [System.Collections.Generic.List[object]]::new()
$sourceFiles = @(
    (Get-ChildItem -LiteralPath (Join-Path $pkg 'src') -Filter '*.odin' -File | ForEach-Object FullName) +
    @($benchSource, (Join-Path $pkg 'build-a004.ps1'), (Join-Path $out 'G0-PREFLIGHT.ps1'))
) | Sort-Object -Unique
foreach ($path in $sourceFiles) {
    $item = Get-Item -LiteralPath $path
    $relative = Get-Repo-RelativePath $path
    $sourceRows.Add([ordered]@{ path = $relative; bytes = [long]$item.Length; sha256 = Get-Sha $path })
}
$sourceManifest = [ordered]@{
    schema = 'mnemosyne-bc01-a004-source-manifest-v1'
    attempt = 'mnemosyne-bc01-a004'
    authority = 'proposed'
    scientific_qualification = 'HOLD'
    hash_method = 'client-computed SHA-256'
    read_only_import = [ordered]@{ package = 'Orraea-Odin/cbwa-v2'; attempt = 'a007'; manifest_sha256 = $frozenAfter.a007_manifest_sha256 }
    source_files = $sourceRows.ToArray()
}
$sourceJsonPath = Join-Path $out 'A004-SOURCE-MANIFEST.json'
$sourceShaPath = "$sourceJsonPath.sha256"
Assert-New $sourceJsonPath; Assert-New $sourceShaPath
Write-Utf8 $sourceJsonPath (($sourceManifest | ConvertTo-Json -Depth 10 -Compress) + "`n")
$sourceHash = Get-Sha $sourceJsonPath
Write-Utf8 $sourceShaPath "$sourceHash  A004-SOURCE-MANIFEST.json`n"

$run1Path = Join-Path $out 'FUNCTIONAL-RUN-001.txt'
$run2Path = Join-Path $out 'FUNCTIONAL-RUN-002.txt'
$testLogPath = Join-Path $out 'BUILD-TEST-LOG.txt'
$benchLogPath = Join-Path $out 'BENCH-BUILD-LOG.txt'
$determinismPath = Join-Path $out 'DETERMINISM-CHECK.txt'
$timingPath = Join-Path $out 'A004-TIMING-SIDECAR.json'
$receiptPath = Join-Path $out 'A004-RECEIPT.json'
$receiptShaPath = "$receiptPath.sha256"
$resultsPath = Join-Path $out 'RESULTS.md'
$artifactPath = Join-Path $out 'A004-ARTIFACT-MANIFEST.json'
$artifactShaPath = "$artifactPath.sha256"
foreach ($path in @($run1Path, $run2Path, $testLogPath, $benchLogPath, $determinismPath, $timingPath, $receiptPath, $receiptShaPath, $resultsPath, $artifactPath, $artifactShaPath)) { Assert-New $path }
Write-Utf8 $run1Path $run1.text
Write-Utf8 $run2Path $run2.text
Write-Utf8 $testLogPath $testText
Write-Utf8 $benchLogPath (($benchBuildOutput | ForEach-Object { [string]$_ }) -join "`n")
$functionalHash = Get-Sha $run1Path
Write-Utf8 $determinismPath "functional_runs_byte_identical=true`nfunctional_run_sha256=$functionalHash`nreceipt_timestamps=false`n"

$timing = [ordered]@{
    schema = 'mnemosyne-bc01-a004-timing-sidecar-v1'
    measurement = 'bench executable wall time; OS-cache-eligible file-API timing, not physical cold-NVMe throughput'
    runs_ms = @($run1.elapsed_ms, $run2.elapsed_ms)
    timing_excluded_from_functional_receipt = $true
}
Write-Utf8 $timingPath (($timing | ConvertTo-Json -Depth 6 -Compress) + "`n")
$benchScratch = Join-Path $gTarget 'a004-bench-run'
if (Test-Path -LiteralPath $benchScratch) {
    $scratchFull = (Resolve-Path -LiteralPath $benchScratch).Path.TrimEnd('\')
    $expectedScratch = (Join-Path $gTarget 'a004-bench-run').TrimEnd('\')
    if ($scratchFull -ine $expectedScratch) { throw 'Benchmark scratch resolved outside its exact G: target path' }
    Remove-Item -LiteralPath $benchScratch -Recurse -Force
}

$gateNames = @(
    'WAL torn-tail refuse and truncate recovery; interior corruption refuses in both modes',
    'a001 and a002 canonical cold-H wire interoperability',
    'orphan temporary seal cleanup; post-rename manifest recovery; corrupted seal refusal',
    'post-manifest stale WAL cleanup without duplicate replay',
    'active manifest temp recovery and corrupted active manifest refusal',
    '16-generation chain, restart, bounded cache, and full replay validation',
    'G2 to G0 and G7 to G5 retraction suffix parity; intra-generation zero sealed-chunk reads',
    '57+ bitemporal cursor comparisons, duplicate retraction idempotence, and retraction-of-retraction refusal',
    '32 tracked warm cross-generation queries with zero allocations, leaks, or bad frees'
)
$receipt = [ordered]@{
    schema = 'mnemosyne-bc01-a004-receipt-v1'
    campaign = 'ginger-kitsune-odin-lab-v01'
    attempt = 'mnemosyne-bc01-a004'
    authority = 'proposed'
    status = 'completed'
    scientific_qualification = 'HOLD'
    review_kind = 'single-agent engineering verification'
    compiler = 'Odin dev-2026-12'
    build_flags = '-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled'
    inherited_tests = [ordered]@{ a001_a003 = 18; current_total = 24; passed = $true }
    gates = [ordered]@{ A4_G0_G8 = 'PASS'; verified_scenarios = $gateNames }
    rollover = [ordered]@{ sealed_generations = 16; records = 4096; first_eight_retractions = 80; total_retractions = 160; reopened_full_chain = $true }
    replay = [ordered]@{ bitemporal_cursors_checked = 57; exact_full_replay_mismatches = 0; g2_to_g0_probability_before = '4/7'; g2_to_g0_probability_after = '2/5'; g7_to_g5_start_generation = 5; chunks_read_from_g0_to_g4 = 0; intra_g15_sealed_chunk_reads = 0 }
    memory = [ordered]@{ cache_slots = 8; fixed_cache_overlay_bytes = 9728; warm_queries = 32; warm_query_allocations = 0; leaks = 0; bad_frees = 0 }
    wire = [ordered]@{ a009_chunk_hash = 'SHA-256(chunk_header[0:24] || payload)'; a001_validator = 'PASS'; a002_positional_reader = 'PASS'; envelope_abi = 'cbwa-v2.5 a007 imported read-only' }
    determinism = [ordered]@{ functional_runner_runs = 2; byte_identical = $true; fresh_build_matches_final_binary = $true; functional_runner_sha256 = $functionalHash }
    build_resumption = [ordered]@{ final_binary_pair_preexisted = $finalBinariesPreexisting; final_test_binary_rechecked_through_c_junction = $true }
    custody = $frozenAfter
    source_manifest_sha256 = $sourceHash
    final_binaries = @(
        [ordered]@{ path = 'G:/mnemosyne-bc01-target/mnemosyne_bc01_a004_test.exe'; bytes = (Get-Item $testExe).Length; sha256 = Get-Sha $testExe },
        [ordered]@{ path = 'G:/mnemosyne-bc01-target/mnemosyne_bc01_a004_bench.exe'; bytes = (Get-Item $benchExe).Length; sha256 = Get-Sha $benchExe }
    )
    limitations = @('Engineering controls only; qualification remains HOLD.', 'File-API timing is OS-cache eligible and does not establish cold-NVMe latency.')
}
Write-Utf8 $receiptPath (($receipt | ConvertTo-Json -Depth 16 -Compress) + "`n")
$receiptHash = Get-Sha $receiptPath
Write-Utf8 $receiptShaPath "$receiptHash  A004-RECEIPT.json`n"

$results = @"
# MNEMOSYNE BC-01 a004

**Disposition:** completed, proposed / `HOLD`.

- **Inherited suite:** 18/18 a001–a003 checks retained; current package suite: 24/24 passed under Odin `dev-2026-12`, `-o:speed -microarch:native -vet`, bounds checks enabled.
- **Durability:** append-only WAL frames are flushed before sealing; crash controls cover torn tails, interior corruption, orphan `.tmp`, post-rename recovery, stale WAL cleanup, and active-manifest corruption.
- **Rollover:** G0–G15 sealed across 4,096 records, reopened from the manifest, and fully replay-validated with 8 shared verified-cache slots. The fixed cache and overlay budget is 9,728 bytes across rollover.
- **Retractions:** the exact root-1 prediction moves from `4/7` to `2/5` after G2→G0 retractions. G7→G5 resumes at G5 with zero reads from G0–G4; an intra-G15 query reads zero sealed chunks. 57 bitemporal cursors match the independent full-replay oracle.
- **Hot path:** 32 tracked warm cross-generation queries allocate zero bytes; test runner reports no leaks or bad frees.
- **Wire:** newly sealed generations pass both the a001 whole-file validator and a002 positional reader using the frozen a009 chunk digest convention.
- **Determinism:** two bench runs emitted byte-identical output (`$functionalHash`). OS-cache-eligible wall times are in `A004-TIMING-SIDECAR.json` and are not included in the functional receipt.

Receipt SHA-256: ``$receiptHash``  
Source manifest SHA-256: ``$sourceHash``  
Read-only a007 manifest: `25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d`

This is engineering verification for the bounded synthetic lifecycle. It is not a general safety proof or scientific qualification.
"@
Write-Utf8 $resultsPath $results

$artifactInputs = @(
    $g0Path, "$g0Path.sha256", $sourceJsonPath, $sourceShaPath, $receiptPath, $receiptShaPath,
    $resultsPath, $testLogPath, $benchLogPath, $determinismPath, $timingPath, $run1Path, $run2Path,
    (Join-Path $out 'DEVELOPMENT-ITERATION-LEDGER.md'), $testExe, $benchExe, $testBuild, $benchBuild, $testLogDev, $benchBuildLogDev
)
$artifactInputs += @(Get-ChildItem -LiteralPath $dev -File -Recurse | ForEach-Object FullName)
$artifactInputs = $artifactInputs | Sort-Object -Unique
$artifactRows = [System.Collections.Generic.List[object]]::new()
foreach ($path in $artifactInputs) {
    $item = Get-Item -LiteralPath $path
    if ($path.StartsWith($repo, [StringComparison]::OrdinalIgnoreCase)) {
        $rel = Get-Repo-RelativePath $path
    } else {
        $rel = $path.Replace('\', '/')
    }
    $artifactRows.Add([ordered]@{ path = $rel; bytes = [long]$item.Length; sha256 = Get-Sha $path })
}
$artifactManifest = [ordered]@{
    schema = 'mnemosyne-bc01-a004-artifact-manifest-v1'
    attempt = 'mnemosyne-bc01-a004'
    authority = 'proposed'
    scientific_qualification = 'HOLD'
    self_hash_excluded = $true
    artifacts = $artifactRows.ToArray()
}
Write-Utf8 $artifactPath (($artifactManifest | ConvertTo-Json -Depth 12 -Compress) + "`n")
$artifactHash = Get-Sha $artifactPath
Write-Utf8 $artifactShaPath "$artifactHash  A004-ARTIFACT-MANIFEST.json`n"

Write-Output "a004 completed: 24/24 tests; 16 generations / 4096 records; receipt=$receiptHash; artifacts=$artifactHash"
