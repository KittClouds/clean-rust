param(
    [string]$WorkspaceRoot = 'C:\code land\clean-rust'
)

$ErrorActionPreference = 'Stop'
$pkg = Join-Path $WorkspaceRoot 'Orraea-Odin\mnemosyne-bc01'
$repoRoot = (Resolve-Path $WorkspaceRoot).Path
$attempt = Join-Path $pkg 'attempts\a003'
$gTarget = 'G:\mnemosyne-bc01-target'
$cTarget = 'C:\mnemosyne-bc01-target'
$odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$a001ManifestPath = Join-Path $pkg 'attempts\a001\A001-ARTIFACT-MANIFEST.json'
$a002ManifestPath = Join-Path $pkg 'attempts\a002\A002-ARTIFACT-MANIFEST-REVISION-03.json'
$a002ReceiptPath = Join-Path $pkg 'attempts\a002\MNEM-BC01-A002-RECEIPT.json'
$a007ManifestPath = Join-Path $repoRoot 'Orraea-Odin\cbwa-v2\CBWA-V2.5-A007-SOURCE-MANIFEST.json'
$a001Exe = Join-Path $gTarget 'mnemosyne_bc01_a001_test.exe'
$a002Exe = Join-Path $gTarget 'mnemosyne_bc01_a002_test.exe'
$testExe = Join-Path $cTarget 'mnemosyne_bc01_a003_test.exe'
$benchExe = Join-Path $gTarget 'mnemosyne_bc01_a003_bench.exe'
$fixtureBase = Join-Path $repoRoot 'experiments\mnemosyne-bc01\attempts\a009\formal-run-02\cold-H'

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Resolve-Artifact([string]$Path) {
    if ($Path.StartsWith('G:/')) { return $Path -replace '^G:/', 'G:\' }
    if ($Path.StartsWith('C:/')) { return $Path -replace '/', '\' }
    return Join-Path $repoRoot ($Path -replace '/', '\')
}

function Assert-Rows([object[]]$Rows, [string]$Label) {
    $verified = [System.Collections.Generic.List[object]]::new()
    foreach ($row in $Rows) {
        $full = Resolve-Artifact ([string]$row.path)
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "$Label missing artifact: $($row.path)" }
        $item = Get-Item -LiteralPath $full
        $sha = Get-Sha256 $full
        if ($item.Length -ne [long]$row.bytes -or $sha -ne [string]$row.sha256) {
            throw "$Label artifact mismatch: $($row.path)"
        }
        $verified.Add([ordered]@{ path = [string]$row.path; bytes = [long]$item.Length; sha256 = $sha })
    }
    return ,$verified.ToArray()
}

function Assert-Frozen-Custody {
    $a007 = Get-Content -LiteralPath $a007ManifestPath -Raw | ConvertFrom-Json
    $a007Hash = Get-Sha256 $a007ManifestPath
    if ($a007Hash -ne '25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d') {
        throw "cbwa a007 manifest hash changed: $a007Hash"
    }
    $a007Rows = @($a007.source_files) + @($a007.execution_log)
    $verifiedA007 = Assert-Rows $a007Rows 'a007'

    $a001Hash = Get-Sha256 $a001ManifestPath
    if ($a001Hash -ne '66dc811c5a2d4a3a9507f30771d5053c5aeeb1741fb69d5fe131b7678bc5dc91') {
        throw "a001 manifest hash changed: $a001Hash"
    }
    $a001 = Get-Content -LiteralPath $a001ManifestPath -Raw | ConvertFrom-Json
    $verifiedA001 = Assert-Rows @($a001.artifacts) 'a001'
    if ((Get-Sha256 $a001Exe) -ne 'ecc40858deaa93a8506d8a2f36d55f3b34e0e2646742de05cca7202ba9a3b31b') {
        throw 'a001 pinned executable hash changed'
    }

    $a002ManifestHash = Get-Sha256 $a002ManifestPath
    if ($a002ManifestHash -ne '9a252b605227658ef8b4cc1b68c7c9031ac5fc17fae3fcd80b5285e1e5d0f1c8') {
        throw "a002 revision 03 manifest hash changed: $a002ManifestHash"
    }
    $a002 = Get-Content -LiteralPath $a002ManifestPath -Raw | ConvertFrom-Json
    $verifiedA002 = Assert-Rows @($a002.artifacts) 'a002 revision 03'
    if ((Get-Sha256 $a002ReceiptPath) -ne 'aec04f6c474f252d75ccc4761390e711cf6bbfda057a8ab0e1a81c2755001335') {
        throw 'a002 receipt hash changed'
    }
    if ((Get-Sha256 $a002Exe) -ne '261df096611b41103cd1a1fd3d11099686e11a4f98032e250c3a39a4f2e8c659') {
        throw 'a002 pinned executable hash changed'
    }
    $a002Receipt = Get-Content -LiteralPath $a002ReceiptPath -Raw | ConvertFrom-Json
    $verifiedA009 = Assert-Rows @($a002Receipt.custody.a009_inputs) 'a009 frozen input'

    return [ordered]@{
        a007_manifest_sha256 = $a007Hash
        a007_verified_file_count = $verifiedA007.Count
        a001_manifest_sha256 = $a001Hash
        a001_verified_artifact_count = $verifiedA001.Count
        a001_test_binary_sha256 = Get-Sha256 $a001Exe
        a002_manifest_revision = 3
        a002_manifest_sha256 = $a002ManifestHash
        a002_verified_artifact_count = $verifiedA002.Count
        a002_receipt_sha256 = Get-Sha256 $a002ReceiptPath
        a002_test_binary_sha256 = Get-Sha256 $a002Exe
        a009_frozen_inputs = @($verifiedA009)
    }
}

function Get-NewPath([string]$Name) {
    $path = Join-Path $attempt $Name
    if (Test-Path -LiteralPath $path) { throw "Append-only output already exists: $path" }
    return $path
}

function Write-Utf8([string]$Path, [string]$Text) {
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}

function Get-Field([hashtable]$Fields, [string]$Key) { return [string]$Fields[$Key] }

if (-not (Test-Path -LiteralPath $odin -PathType Leaf)) { throw "Pinned Odin compiler missing: $odin" }
if (-not (Test-Path -LiteralPath $gTarget -PathType Container)) { throw "G target missing: $gTarget" }
$targetJunction = Get-Item -Force -LiteralPath $cTarget
if ($targetJunction.LinkType -ne 'Junction' -or (Resolve-Path $targetJunction.Target).Path -ne (Resolve-Path $gTarget).Path) {
    throw "Expected $cTarget to be a junction to $gTarget"
}
New-Item -ItemType Directory -Force -Path $attempt | Out-Null
$artifactManifestPath = Get-NewPath 'A003-ARTIFACT-MANIFEST.json'
$artifactManifestShaPath = Get-NewPath 'A003-ARTIFACT-MANIFEST.json.sha256'
$receiptPath = Get-NewPath 'MNEM-BC01-A003-RECEIPT.json'
$receiptShaPath = Get-NewPath 'MNEM-BC01-A003-RECEIPT.json.sha256'
$sourceManifestPath = Get-NewPath 'A003-SOURCE-MANIFEST.json'
$sourceManifestShaPath = Get-NewPath 'A003-SOURCE-MANIFEST.json.sha256'
$testLogPath = Get-NewPath 'BUILD-TEST-LOG.txt'
$pinnedLogPath = Get-NewPath 'A002-PINNED-TEST-LOG.txt'
$benchBuildLogPath = Get-NewPath 'BENCH-BUILD-LOG.txt'
$run1Path = Get-NewPath 'FUNCTIONAL-RUN-001.txt'
$run2Path = Get-NewPath 'FUNCTIONAL-RUN-002.txt'
$determinismPath = Get-NewPath 'DETERMINISM-CHECK.txt'
$resultsPath = Get-NewPath 'RESULTS.md'

$custodyBefore = Assert-Frozen-Custody

$odinCommon = @('-define:ODIN_TEST_RANDOM_SEED=20261218', '-define:ODIN_TEST_THREADS=1', '-o:speed', '-microarch:native', '-vet', '-vet-packages:mnemosyne_bc01', "-collection:kitsune=$(Join-Path $repoRoot 'Orraea-Odin\kitsune-fst\src')")
Push-Location $repoRoot
try {
    $oldOutput = & $a002Exe 2>&1
    $oldExit = $LASTEXITCODE
    $oldText = (($oldOutput | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    Write-Utf8 $pinnedLogPath $oldText
    if ($oldExit -ne 0 -or $oldText -notmatch 'Finished 13 tests.*All tests were successful') {
        throw 'Pinned a002 regression executable did not report 13 passing tests'
    }

    $testArgs = @('test', (Join-Path $pkg 'src'), "-out:$testExe", '-keep-executable') + $odinCommon
    $testOutput = & $odin @testArgs 2>&1
    $testExit = $LASTEXITCODE
    $testText = (($testOutput | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    Write-Utf8 $testLogPath $testText
    if ($testExit -ne 0 -or $testText -notmatch 'Finished 17 tests.*All tests were successful') {
        throw 'a003 source suite did not report 17 passing tests'
    }

    $benchArgs = @('build', (Join-Path $pkg 'bench\a003_main.odin'), '-file', "-out:$benchExe", '-keep-executable', '-o:speed', '-microarch:native', '-vet', '-vet-packages:mnemosyne_bc01', "-collection:kitsune=$(Join-Path $repoRoot 'Orraea-Odin\kitsune-fst\src')")
    $benchBuildOutput = & $odin @benchArgs 2>&1
    $benchBuildExit = $LASTEXITCODE
    $benchBuildText = (($benchBuildOutput | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    Write-Utf8 $benchBuildLogPath $benchBuildText
    if ($benchBuildExit -ne 0) { throw 'a003 deterministic functional runner failed to build' }

    $run1Lines = & $benchExe 2>&1
    $run1Exit = $LASTEXITCODE
    $run1Text = (($run1Lines | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    Write-Utf8 $run1Path $run1Text
    $run2Lines = & $benchExe 2>&1
    $run2Exit = $LASTEXITCODE
    $run2Text = (($run2Lines | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    Write-Utf8 $run2Path $run2Text
    if ($run1Exit -ne 0 -or $run2Exit -ne 0) { throw 'a003 functional runner failed' }
    if ($run1Text -cne $run2Text) { throw 'a003 functional output is not byte-deterministic' }
    if ($run1Text -notmatch 'status=PASS' -or $run1Text -notmatch 'q40_warm_query_allocations=0') {
        throw 'a003 functional output is missing a required pass field'
    }
    Write-Utf8 $determinismPath "two independent runner outputs are byte-identical`n"
} finally {
    Pop-Location
}

$fields = @{}
foreach ($line in $run1Text -split "`r?`n") {
    if ($line -match '^([^=]+)=(.*)$') { $fields[$Matches[1]] = $Matches[2] }
}
foreach ($required in @('posterior_success_failure','posterior_failure_success','prediction_success_failure','prediction_failure_success','prediction_after_retraction','q40_observations','q40_retractions','coupled_full_states','coupled_z_conditioned_states','coupled_transition_checks','symmetric_tick0_checks','asymmetric_tick0_concrete','asymmetric_tick0_quotient','asymmetric_tick2_concrete','asymmetric_tick2_quotient','refined_quotient_states')) {
    if (-not $fields.ContainsKey($required)) { throw "Functional receipt field missing: $required" }
}

$sourceRows = [System.Collections.Generic.List[object]]::new()
Get-ChildItem -LiteralPath $pkg -Recurse -File -Filter '*.odin' | Sort-Object FullName | ForEach-Object {
    $relative = $_.FullName.Substring($repoRoot.Length + 1).Replace('\','/')
    $sourceRows.Add([ordered]@{ path = $relative; bytes = [long]$_.Length; sha256 = Get-Sha256 $_.FullName })
}
foreach ($sourcePath in @((Join-Path $pkg 'build-a003.ps1'), (Join-Path $pkg 'README.md'))) {
    $item = Get-Item -LiteralPath $sourcePath
    $relative = $item.FullName.Substring($repoRoot.Length + 1).Replace('\','/')
    $sourceRows.Add([ordered]@{ path = $relative; bytes = [long]$item.Length; sha256 = Get-Sha256 $sourcePath })
}
$sourceManifest = [ordered]@{
    schema = 'mnemosyne-bc01-a003-source-manifest-v1'
    attempt = 'mnemosyne-bc01-a003'
    hash_method = 'client-computed SHA-256'
    source_files = @($sourceRows)
}
$sourceJson = (ConvertTo-Json -InputObject $sourceManifest -Depth 12 -Compress) + "`n"
Write-Utf8 $sourceManifestPath $sourceJson
$sourceManifestHash = Get-Sha256 $sourceManifestPath
Write-Utf8 $sourceManifestShaPath "$sourceManifestHash  A003-SOURCE-MANIFEST.json`n"

$a003TestHash = Get-Sha256 $testExe
$a003BenchHash = Get-Sha256 $benchExe
$functional = [ordered]@{
    rat128 = [ordered]@{
        posterior_success_failure = $fields.posterior_success_failure
        posterior_failure_success = $fields.posterior_failure_success
        prediction_success_failure = $fields.prediction_success_failure
        prediction_failure_success = $fields.prediction_failure_success
        prediction_after_retraction = $fields.prediction_after_retraction
        viability_flipped = [bool]::Parse($fields.viability_flipped)
        overflow_status = $fields.rat128_overflow_status
    }
    q40 = [ordered]@{
        observations = [int]$fields.q40_observations
        retractions = [int]$fields.q40_retractions
        ambiguous_reconstitutions = [int]$fields.q40_ambiguous_reconstitutions
        retraction_reconstitutions = [int]$fields.q40_retraction_reconstitutions
        posterior_z1_interval_q40 = @([uint64]$fields.q40_posterior_z1_lo, [uint64]$fields.q40_posterior_z1_hi)
        predictive_success_interval_q40 = @([uint64]$fields.q40_predictive_lo, [uint64]$fields.q40_predictive_hi)
        warm_query_allocations = [uint64]$fields.q40_warm_query_allocations
        arithmetic_note = 'Q40 interval with u128 intermediates; not arbitrary-precision exact posterior'
    }
    survival_quotient = [ordered]@{
        full_states = [int]$fields.coupled_full_states
        z_conditioned_states = [int]$fields.coupled_z_conditioned_states
        concrete_transition_checks = [int]$fields.coupled_transition_checks
        z_conditioned_lumpable = [bool]::Parse($fields.coupled_z_conditioned_lumpable)
        z_blind_counterexample = [bool]::Parse($fields.coupled_z_blind_counterexample)
        coupled_viability_parity = [bool]::Parse($fields.coupled_viability_parity)
        live_states = [int]$fields.coupled_viability_live_states
        fixedpoint_rounds = [int]$fields.coupled_viability_fixedpoint_rounds
        plain_viability_parity = [bool]::Parse($fields.plain_viability_parity)
    }
    cost_quotient = [ordered]@{
        symmetric_quotient_states = [int]$fields.symmetric_quotient_states
        symmetric_tick0_checks = [int]$fields.symmetric_tick0_checks
        symmetric_tick2_checks = [int]$fields.symmetric_tick2_checks
        asymmetric_tick0_concrete = [int]$fields.asymmetric_tick0_concrete
        asymmetric_tick0_quotient = [int]$fields.asymmetric_tick0_quotient
        asymmetric_tick2_concrete = [int]$fields.asymmetric_tick2_concrete
        asymmetric_tick2_quotient = [int]$fields.asymmetric_tick2_quotient
        refined_quotient_states = [int]$fields.refined_quotient_states
        refined_tick0_checks = [int]$fields.refined_tick0_checks
        refined_tick2_checks = [int]$fields.refined_tick2_checks
        stale_tick_refused = [bool]::Parse($fields.cost_tick_stale_refused)
    }
}

$receipt = [ordered]@{
    schema = 'mnemosyne-bc01-a003-functional-receipt-v1'
    campaign = 'ginger-kitsune-odin-lab-v01'
    attempt = 'mnemosyne-bc01-a003'
    authority = 'proposed'
    status = 'completed'
    scientific_qualification = 'HOLD'
    review_kind = 'single-agent engineering verification'
    compiler = 'Odin dev-2026-12'
    build_flags = @('-o:speed','-microarch:native','-vet','-vet-packages:mnemosyne_bc01','bounds checks ON')
    gates = [ordered]@{ a002_pinned_tests = 13; current_source_tests = 17; all_passed = $true; deterministic_functional_runs = 2 }
    custody = $custodyBefore
    source_manifest_sha256 = $sourceManifestHash
    binaries = [ordered]@{
        a003_test = [ordered]@{ path = 'G:/mnemosyne-bc01-target/mnemosyne_bc01_a003_test.exe'; bytes = (Get-Item -LiteralPath $testExe).Length; sha256 = $a003TestHash }
        a003_functional_runner = [ordered]@{ path = 'G:/mnemosyne-bc01-target/mnemosyne_bc01_a003_bench.exe'; bytes = (Get-Item -LiteralPath $benchExe).Length; sha256 = $a003BenchHash }
    }
    functional = $functional
    interpretation = 'Finite exact-rational and finite-state engineering checks against frozen a009 controls; not a general safety proof or scientific qualification.'
}
$receiptJson = (ConvertTo-Json -InputObject $receipt -Depth 16 -Compress) + "`n"
Write-Utf8 $receiptPath $receiptJson
$receiptHash = Get-Sha256 $receiptPath
Write-Utf8 $receiptShaPath "$receiptHash  MNEM-BC01-A003-RECEIPT.json`n"

$results = @(
    '# MNEMOSYNE BC-01 a003 results',
    '',
    '**Disposition:** completed engineering gate; authority `proposed`, scientific qualification `HOLD`.',
    '',
    '## Continuation checks',
    '',
    "- Exact Rat128 coupled posteriors: success-to-failure $($fields.posterior_success_failure); failure-to-success $($fields.posterior_failure_success).",
    "- Predictions: $($fields.prediction_success_failure) and $($fields.prediction_failure_success); after retraction $($fields.prediction_after_retraction), crossing the 1/2 viability threshold.",
    "- Rat128 overflow is explicitly returned as $($fields.rat128_overflow_status).",
    "- Q40 read the frozen a009 1024-byte layout: $($fields.q40_observations) observations, $($fields.q40_retractions) retractions, $($fields.q40_ambiguous_reconstitutions) ambiguous reconstitutions, and $($fields.q40_retraction_reconstitutions) retraction reconstitutions. The positional reader and fixed overlay recorded $($fields.q40_warm_query_allocations) warm query allocations.",
    '',
    '## Quotient checks',
    '',
    "- Coupled survival: $($fields.coupled_full_states) states to $($fields.coupled_z_conditioned_states) Z-stratified quotient states; $($fields.coupled_transition_checks) transition comparisons; Z-conditioned lumpability and fixed-point parity passed, while Z-blind grouping retained its counterexample.",
    "- Symmetric directed-cost quotient: $($fields.symmetric_quotient_states) quotient states and $($fields.symmetric_tick0_checks) comparisons at each of ticks 0 and 2.",
    "- Asymmetric controls: tick 0 concrete/quotient distance $($fields.asymmetric_tick0_concrete) / $($fields.asymmetric_tick0_quotient); tick 2 $($fields.asymmetric_tick2_concrete) / unreachable ($($fields.asymmetric_tick2_quotient)). Refinement to $($fields.refined_quotient_states) singleton states passed $($fields.refined_tick0_checks) comparisons at each tick. Stale tick stamps refused queries.",
    '',
    '## Verification and limits',
    '',
    'The pinned a002 executable passed 13 tests; current source passed 17 tests including a003. Two deterministic functional-runner outputs matched byte-for-byte. Frozen a007, a001, a002 and a009 inputs were checked before and after. This verifies finite model behavior and integration against the listed fixtures. It does not establish general continuation-space soundness, unbounded-stream guarantees, or scientific qualification.',
    '',
    "Receipt SHA-256: $receiptHash",
    "Source manifest SHA-256: $sourceManifestHash"
) -join "`n"
Write-Utf8 $resultsPath ($results.Trim() + "`n")

$custodyAfter = Assert-Frozen-Custody
$custodyBeforeJson = ConvertTo-Json -InputObject $custodyBefore -Depth 12 -Compress
$custodyAfterJson = ConvertTo-Json -InputObject $custodyAfter -Depth 12 -Compress
if ($custodyBeforeJson -cne $custodyAfterJson) { throw 'Frozen custody readback changed during a003 execution' }

$inventoryPaths = [System.Collections.Generic.List[string]]::new()
foreach ($file in Get-ChildItem -LiteralPath $pkg -Recurse -File) {
    if ($file.FullName -eq $artifactManifestPath -or $file.FullName -eq $artifactManifestShaPath) { continue }
    $inventoryPaths.Add($file.FullName)
}
$inventoryPaths.Add($testExe)
$inventoryPaths.Add($benchExe)
$inventoryPaths.Add((Join-Path $gTarget 'mnemosyne_bc01_a003_test_dev_001.exe'))
$inventoryPaths.Add((Join-Path $gTarget 'mnemosyne_bc01_a003_bench_dev_001.exe'))
$inventoryPaths.Add((Join-Path $gTarget 'mnemosyne_bc01_a003_test_dev_candidate.exe'))
$inventoryPaths.Add((Join-Path $gTarget 'mnemosyne_bc01_a003_bench_dev_candidate.exe'))
$artifactRows = [System.Collections.Generic.List[object]]::new()
foreach ($full in ($inventoryPaths | Sort-Object -Unique)) {
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
    $item = Get-Item -LiteralPath $full
    if ($full.StartsWith($repoRoot, [StringComparison]::OrdinalIgnoreCase)) {
        $path = $full.Substring($repoRoot.Length + 1).Replace('\','/')
    } else {
        $path = 'G:/' + $full.Substring(3).Replace('\','/')
    }
    $artifactRows.Add([ordered]@{ path = $path; bytes = [long]$item.Length; sha256 = Get-Sha256 $full })
}
$artifactManifest = [ordered]@{
    schema = 'mnemosyne-bc01-a003-artifact-manifest-v1'
    attempt = 'mnemosyne-bc01-a003'
    authority = 'proposed'
    scientific_qualification = 'HOLD'
    hash_method = 'client-computed SHA-256; manifest and sidecar self-excluded'
    artifacts = @($artifactRows)
}
$artifactJson = (ConvertTo-Json -InputObject $artifactManifest -Depth 16 -Compress) + "`n"
Write-Utf8 $artifactManifestPath $artifactJson
$artifactHash = Get-Sha256 $artifactManifestPath
Write-Utf8 $artifactManifestShaPath "$artifactHash  A003-ARTIFACT-MANIFEST.json`n"

Write-Output "a002 pinned tests: 13/13"
Write-Output "a003 source tests: 17/17"
Write-Output "a003 functional outputs: byte-identical"
Write-Output "a003 receipt SHA-256: $receiptHash"
Write-Output "a003 artifact manifest SHA-256: $artifactHash"
Write-Output "frozen custody verified before and after"
