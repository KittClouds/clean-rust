param([switch]$PreflightOnly)

$ErrorActionPreference = 'Stop'

$PkgRoot = $PSScriptRoot
$RepoRoot = (Resolve-Path (Join-Path $PkgRoot '..\..')).Path
$AttemptDir = Join-Path $PkgRoot 'attempts\a002'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$GTarget = 'G:\mnemosyne-bc01-target'
$CTarget = 'C:\mnemosyne-bc01-target'
$CbwaDir = Join-Path $RepoRoot 'Orraea-Odin\cbwa-v2'
$CbwaManifestPath = Join-Path $CbwaDir 'CBWA-V2.5-A007-SOURCE-MANIFEST.json'
$A001ManifestPath = Join-Path $PkgRoot 'attempts\a001\A001-ARTIFACT-MANIFEST.json'
$A001Exe = Join-Path $GTarget 'mnemosyne_bc01_a001_test.exe'
$ReceiptPath = Join-Path $AttemptDir 'MNEM-BC01-A002-RECEIPT.json'
$TimingPath = Join-Path $AttemptDir 'MNEM-BC01-A002-TIMING-SIDECAR.json'
$DeterminismPath = Join-Path $AttemptDir 'DETERMINISM-CHECK.txt'
$BuildLogPath = Join-Path $AttemptDir 'BUILD-TEST-LOG.txt'
$ResultsPath = Join-Path $AttemptDir 'RESULTS.md'
$ArtifactManifestPath = Join-Path $AttemptDir 'A002-ARTIFACT-MANIFEST.json'
$ArtifactManifestShaPath = "$ArtifactManifestPath.sha256"

$ExpectedCbwaManifestSha = '25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d'
$ExpectedA001ManifestSha = '66dc811c5a2d4a3a9507f30771d5053c5aeeb1741fb69d5fe131b7678bc5dc91'
$ExpectedA001ExeSha = 'ecc40858deaa93a8506d8a2f36d55f3b34e0e2646742de05cca7202ba9a3b31b'
$ExpectedA009ReceiptSha = '48c1ce0d17ace5cb11ab4167bd5bc793a2277d117fd86b9ba553cf2d29ac906d'
$ExpectedA009OracleSha = '972041d5bc4195ee6e7681b9dc658c5f9f669f4bd01727431ad9d3d3a66918df'
$ExpectedA009ScriptSha = 'a27811e7e7db746542778cb49ad39dde9ebc4618d0d850e4793a2af4d6287679'
$ExpectedTraceSha = '37d2c3b6312eaf4d5fd3e0b2c1569a874eff7081cafb7a0777dd254a5cca4fc2'

$FixtureSpecs = @(
    [ordered]@{ cap = 64; path = 'experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-64B/cold_H.bin'; bytes = 75968; sha256 = '98a20783b24e759f0fdff676e86144c4a3d8b6f4d6beaadb103a805a6e6f7572'; router_bytes = 8525360; router_sha = 75969; oracle_bytes = 29361168; oracle_sha = 262003; open_bytes = 17168 },
    [ordered]@{ cap = 256; path = 'experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-256B/cold_H.bin'; bytes = 35648; sha256 = '3b0bc551c0fd59be19a57a90799f8ea391e4c1ce205c9a312d14f9df567e3d9b'; router_bytes = 4687152; router_sha = 15409; oracle_bytes = 16054928; oracle_sha = 52803; open_bytes = 3728 },
    [ordered]@{ cap = 1024; path = 'experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-1024B/cold_H.bin'; bytes = 27968; sha256 = '143a8603e15f7f8eb6d512ae33b309abf9a23fd19a4fff4f38a92b9a8fa7ad21'; router_bytes = 4151952; router_sha = 3875; oracle_bytes = 13885712; oracle_sha = 12955; open_bytes = 1168 },
    [ordered]@{ cap = 4096; path = 'experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-4096B/cold_H.bin'; bytes = 26240; sha256 = 'fae8fafc6e97cf51281c8ab9fad47507190ec5a5533e14ec0967ddd95985cec6'; router_bytes = 4852208; router_sha = 1177; oracle_bytes = 14775968; oracle_sha = 3592; open_bytes = 592 }
)

$A009OtherPins = @(
    [ordered]@{ path = 'experiments/mnemosyne-bc01/attempts/a009/MNEM-BC01-B-A009-RECEIPT.json'; bytes = 13125; sha256 = $ExpectedA009ReceiptSha },
    [ordered]@{ path = 'experiments/mnemosyne-bc01/attempts/a009/independent_oracle_a009.py'; bytes = 30066; sha256 = $ExpectedA009OracleSha },
    [ordered]@{ path = 'experiments/mnemosyne-bc01/attempts/a009/cold_h_a009.py'; bytes = 19945; sha256 = $ExpectedA009ScriptSha }
)

$BuildLines = [System.Collections.Generic.List[string]]::new()
$BuildLines.Add('MNEMOSYNE BC01 a002 positional Cold-H build and verification')
$BuildLines.Add("Compiler: $Odin")
$BuildLines.Add('Flags: -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled')
$BuildLines.Add('Output device: G:; test path: C: junction to G:')

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Resolve-ManifestPath([string]$Path) {
    if ($Path -match '^[A-Za-z]:[/\\]') { return $Path.Replace('/', '\') }
    return Join-Path $RepoRoot $Path.Replace('/', '\')
}

function Assert-FilePin([string]$Path, [long]$Bytes, [string]$Sha256, [string]$Label) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "$Label is missing: $Path" }
    $item = Get-Item -LiteralPath $Path
    $actual = Get-Sha256 $Path
    if ($item.Length -ne $Bytes -or $actual -ne $Sha256) {
        throw "$Label changed: $Path bytes=$($item.Length) sha256=$actual"
    }
}

function Get-FrozenSnapshot {
    Assert-FilePin $CbwaManifestPath 6514 $ExpectedCbwaManifestSha 'a007 source manifest'
    $cbwa = Get-Content -LiteralPath $CbwaManifestPath -Raw | ConvertFrom-Json
    $cbwaFiles = @()
    foreach ($entry in $cbwa.source_files) {
        $path = Resolve-ManifestPath $entry.path
        Assert-FilePin $path ([long]$entry.bytes) $entry.sha256 "cbwa source $($entry.path)"
        $cbwaFiles += [ordered]@{ path = $entry.path; bytes = [long]$entry.bytes; sha256 = $entry.sha256 }
    }
    $logEntry = $cbwa.execution_log
    $logPath = Resolve-ManifestPath $logEntry.path
    Assert-FilePin $logPath ([long]$logEntry.bytes) $logEntry.sha256 'cbwa a007 execution log'
    if ($cbwaFiles.Count -ne 28) { throw "Expected 28 a007 source files, found $($cbwaFiles.Count)" }

    Assert-FilePin $A001ManifestPath 2840 $ExpectedA001ManifestSha 'a001 artifact manifest'
    $a001 = Get-Content -LiteralPath $A001ManifestPath -Raw | ConvertFrom-Json
    foreach ($entry in $a001.artifacts) {
        $path = Resolve-ManifestPath $entry.path
        Assert-FilePin $path ([long]$entry.bytes) $entry.sha256 "a001 artifact $($entry.path)"
    }
    Assert-FilePin $A001Exe 515584 $ExpectedA001ExeSha 'a001 test binary'

    $a009Pins = @()
    foreach ($entry in $A009OtherPins) {
        $path = Resolve-ManifestPath $entry.path
        Assert-FilePin $path $entry.bytes $entry.sha256 "a009 pinned input $($entry.path)"
        $a009Pins += [ordered]@{ path = $entry.path; bytes = $entry.bytes; sha256 = $entry.sha256 }
    }
    foreach ($entry in $FixtureSpecs) {
        $path = Resolve-ManifestPath $entry.path
        Assert-FilePin $path $entry.bytes $entry.sha256 "a009 Cold-H fixture $($entry.cap)B"
        $a009Pins += [ordered]@{ path = $entry.path; bytes = $entry.bytes; sha256 = $entry.sha256 }
    }
    return [ordered]@{
        cbwa_manifest_sha256 = $ExpectedCbwaManifestSha
        cbwa_source_count = $cbwaFiles.Count
        cbwa_sources = $cbwaFiles
        cbwa_execution_log_sha256 = $logEntry.sha256
        a001_manifest_sha256 = $ExpectedA001ManifestSha
        a001_artifact_count = $a001.artifacts.Count
        a001_test_binary_sha256 = $ExpectedA001ExeSha
        a009_inputs = $a009Pins
    }
}

function Parse-BenchOutput([object[]]$Lines) {
    $rows = @()
    foreach ($lineObject in $Lines) {
        $line = [string]$lineObject
        if (-not $line.StartsWith('RESULT|')) { continue }
        $p = $line.Split('|')
        if ($p.Count -ne 25) { throw "Malformed benchmark row with $($p.Count) columns: $line" }
        $rows += [ordered]@{
            cap = [uint32]$p[1]
            cache_slots = [uint32]$p[2]
            status_code = [uint32]$p[3]
            queries = [uint32]$p[4]
            retractions = [uint32]$p[5]
            reconstitutions = [uint32]$p[6]
            fast_safe = [uint32]$p[7]
            fast_unsafe = [uint32]$p[8]
            router_open_bytes = [uint64]$p[9]
            router_retraction_bytes = [uint64]$p[10]
            router_reconstitution_bytes = [uint64]$p[11]
            router_total_bytes = [uint64]$p[12]
            router_sha_checks = [uint64]$p[13]
            oracle_open_bytes = [uint64]$p[14]
            oracle_replay_bytes = [uint64]$p[15]
            oracle_total_bytes = [uint64]$p[16]
            oracle_sha_checks = [uint64]$p[17]
            cache_hits = [uint64]$p[18]
            cache_misses = [uint64]$p[19]
            warm_query_allocations = [uint64]$p[20]
            decision_trace_sha256 = [string]$p[21]
            fixture_ingest_bytes_excluded = [uint64]$p[22]
            fixture_ingest_sha_checks_excluded = [uint64]$p[23]
            elapsed_ms = [double]::Parse($p[24], [Globalization.CultureInfo]::InvariantCulture)
        }
    }
    if ($rows.Count -ne 12) { throw "Expected 12 benchmark rows, found $($rows.Count)" }
    foreach ($row in $rows) {
        if ($row.status_code -ne 0 -or $row.queries -ne 1000 -or $row.retractions -ne 50 -or
            $row.warm_query_allocations -ne 0 -or $row.decision_trace_sha256 -ne $ExpectedTraceSha) {
            throw "A009 benchmark gate failed for cap=$($row.cap), cache_slots=$($row.cache_slots)"
        }
    }
    foreach ($fixture in $FixtureSpecs) {
        $row = $rows | Where-Object { $_.cap -eq $fixture.cap -and $_.cache_slots -eq 0 } | Select-Object -First 1
        if ($row.router_total_bytes -ne $fixture.router_bytes -or $row.router_sha_checks -ne $fixture.router_sha -or
            $row.router_open_bytes -ne $fixture.open_bytes -or $row.oracle_total_bytes -ne $fixture.oracle_bytes -or
            $row.oracle_sha_checks -ne $fixture.oracle_sha -or $row.reconstitutions -ne 423 -or
            $row.fast_safe -ne 317 -or $row.fast_unsafe -ne 260) {
            throw "Frozen a009 counters differ for cap=$($fixture.cap)"
        }
    }
    foreach ($cap in @(1024, 4096)) {
        $series = @($rows | Where-Object { $_.cap -eq $cap } | Sort-Object cache_slots)
        for ($i = 1; $i -lt $series.Count; $i++) {
            if ($series[$i].router_total_bytes -gt $series[$i-1].router_total_bytes -or
                $series[$i].router_sha_checks -gt $series[$i-1].router_sha_checks) {
                throw "Cache monotonicity failed for cap=$cap"
            }
        }
    }
    return ,$rows
}

function Get-CanonicalRows([object[]]$Rows) {
    $out = @()
    foreach ($r in $Rows) {
        $out += [ordered]@{
            cap = $r.cap
            cache_slots = $r.cache_slots
            status_code = $r.status_code
            queries = $r.queries
            retractions = $r.retractions
            reconstitutions = $r.reconstitutions
            fast_safe = $r.fast_safe
            fast_unsafe = $r.fast_unsafe
            router_open_bytes = $r.router_open_bytes
            router_retraction_bytes = $r.router_retraction_bytes
            router_reconstitution_bytes = $r.router_reconstitution_bytes
            router_total_bytes = $r.router_total_bytes
            router_sha_checks = $r.router_sha_checks
            oracle_open_bytes = $r.oracle_open_bytes
            oracle_replay_bytes = $r.oracle_replay_bytes
            oracle_total_bytes = $r.oracle_total_bytes
            oracle_sha_checks = $r.oracle_sha_checks
            cache_hits = $r.cache_hits
            cache_misses = $r.cache_misses
            warm_query_allocations = $r.warm_query_allocations
            decision_trace_sha256 = $r.decision_trace_sha256
            fixture_ingest_bytes_excluded = $r.fixture_ingest_bytes_excluded
            fixture_ingest_sha_checks_excluded = $r.fixture_ingest_sha_checks_excluded
        }
    }
    return ,$out
}

function Write-Utf8NoBom([string]$Path, [string]$Text) {
    [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($false))
}

function Add-Artifact([System.Collections.Generic.List[object]]$List, [string]$Path, [string]$Label) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Missing final artifact: $Path" }
    $item = Get-Item -LiteralPath $Path
    $List.Add([ordered]@{ path = $Label; bytes = [long]$item.Length; sha256 = (Get-Sha256 $Path) })
}

if (-not (Test-Path -LiteralPath $Odin -PathType Leaf)) { throw "Pinned Odin compiler missing: $Odin" }
if (-not (Test-Path -LiteralPath $GTarget -PathType Container)) { throw "G: target is missing: $GTarget" }
$link = Get-Item -Force -LiteralPath $CTarget
if ($link.LinkType -ne 'Junction' -or (Resolve-Path $link.Target).Path -ne (Resolve-Path $GTarget).Path) {
    throw "Expected $CTarget to be a junction to $GTarget"
}
if (Test-Path -LiteralPath $AttemptDir) { throw "a002 attempt directory already exists; refusing to overwrite: $AttemptDir" }
foreach ($path in @($ReceiptPath, $TimingPath, $DeterminismPath, $BuildLogPath, $ResultsPath, $ArtifactManifestPath, $ArtifactManifestShaPath)) {
    if (Test-Path -LiteralPath $path) { throw "Refusing to overwrite existing a002 artifact: $path" }
}
$FinalTestExe = Join-Path $GTarget 'mnemosyne_bc01_a002_test.exe'
$FinalBenchExe = Join-Path $GTarget 'mnemosyne_bc01_a002_bench.exe'
foreach ($path in @($FinalTestExe, $FinalBenchExe)) {
    if (Test-Path -LiteralPath $path) { throw "Refusing to overwrite an existing final binary: $path" }
}

$FrozenBefore = Get-FrozenSnapshot
$BuildLines.Add("G0 preflight passed: cbwa sources=$($FrozenBefore.cbwa_source_count), a001 artifacts=$($FrozenBefore.a001_artifact_count), a009 inputs=$($FrozenBefore.a009_inputs.Count)")
$TestCandidate = Join-Path $CTarget 'mnemosyne_bc01_a002_test_candidate_001.exe'
$BenchCandidate = Join-Path $GTarget 'mnemosyne_bc01_a002_bench_candidate_001.exe'
foreach ($path in @($TestCandidate, $BenchCandidate)) {
    if (Test-Path -LiteralPath $path) { throw "Refusing to overwrite candidate binary: $path" }
}
if ($PreflightOnly) {
    Write-Output "G0 preflight passed: $($FrozenBefore.cbwa_source_count) cbwa sources, $($FrozenBefore.a001_artifact_count) a001 artifacts, $($FrozenBefore.a009_inputs.Count) a009 inputs."
    return
}
New-Item -ItemType Directory -Path $AttemptDir | Out-Null

Push-Location $RepoRoot
try {
    $BuildLines.Add('--- pinned a001 regression binary ---')
    $oldOutput = & $A001Exe 2>&1
    foreach ($line in $oldOutput) { $BuildLines.Add([string]$line) }
    if ($LASTEXITCODE -ne 0) { throw "Pinned a001 test executable exited with $LASTEXITCODE" }

    $CollectionKitsune = "-collection:kitsune=$(Join-Path $RepoRoot 'Orraea-Odin\kitsune-fst\src')"
    $BuildLines.Add('--- complete mnemosyne-bc01 source test suite ---')
    $testArgs = @(
        'test', (Join-Path $PkgRoot 'src'),
        "-out:$TestCandidate", '-keep-executable',
        '-define:ODIN_TEST_RANDOM_SEED=20261218', '-define:ODIN_TEST_THREADS=1',
        '-o:speed', '-microarch:native', '-vet', '-vet-packages:mnemosyne_bc01',
        $CollectionKitsune
    )
    $testOutput = & $Odin @testArgs 2>&1
    foreach ($line in $testOutput) { $BuildLines.Add([string]$line) }
    if ($LASTEXITCODE -ne 0) { throw "Odin a002 tests exited with $LASTEXITCODE" }
    $testSummary = [string]($testOutput | Where-Object { [string]$_ -match '^Finished \d+ tests' } | Select-Object -Last 1)
    if ($testSummary -notmatch '^Finished 13 tests') { throw "Expected 13 total a001+a002 tests; received: $testSummary" }

    $BuildLines.Add('--- benchmark harness build ---')
    $benchArgs = @(
        'build', (Join-Path $PkgRoot 'bench\cold_h_a002_bench.odin'), '-file',
        "-out:$BenchCandidate", '-keep-executable',
        '-o:speed', '-microarch:native', '-vet', '-vet-packages:mnemosyne_bc01,main',
        $CollectionKitsune
    )
    $benchBuildOutput = & $Odin @benchArgs 2>&1
    foreach ($line in $benchBuildOutput) { $BuildLines.Add([string]$line) }
    if ($LASTEXITCODE -ne 0) { throw "Odin a002 benchmark build exited with $LASTEXITCODE" }

    $benchRuns = @()
    for ($run = 1; $run -le 2; $run++) {
        $BuildLines.Add("--- deterministic benchmark run $run ---")
        $runOutput = & $BenchCandidate 2>&1
        $runExit = $LASTEXITCODE
        foreach ($line in $runOutput) { $BuildLines.Add([string]$line) }
        if ($runExit -ne 0) { throw "Benchmark run $run exited with $runExit" }
        $benchRuns += ,(Parse-BenchOutput $runOutput)
    }

    $canonicalRows1 = Get-CanonicalRows $benchRuns[0]
    $canonicalRows2 = Get-CanonicalRows $benchRuns[1]
    $canonicalRowsJson1 = (ConvertTo-Json -InputObject $canonicalRows1 -Depth 12 -Compress) + "`n"
    $canonicalRowsJson2 = (ConvertTo-Json -InputObject $canonicalRows2 -Depth 12 -Compress) + "`n"
    if ($canonicalRowsJson1 -cne $canonicalRowsJson2) { throw 'Canonical benchmark result rows changed between runs' }

    $FinalFrozen = Get-FrozenSnapshot
    if ((ConvertTo-Json -InputObject $FrozenBefore -Depth 12 -Compress) -cne (ConvertTo-Json -InputObject $FinalFrozen -Depth 12 -Compress)) {
        throw 'A frozen cbwa, a001 or a009 artifact changed during a002 execution'
    }

    Copy-Item -LiteralPath $TestCandidate -Destination $FinalTestExe
    Copy-Item -LiteralPath $BenchCandidate -Destination $FinalBenchExe

    $inputPins = @($FinalFrozen.a009_inputs)
    $layoutRows = @($canonicalRows1 | Where-Object { $_.cache_slots -eq 0 })
    $cacheRows = @()
    foreach ($cap in @(1024, 4096)) {
        foreach ($slots in @(0, 4, 16, 32)) {
            $cacheRows += $canonicalRows1 | Where-Object { $_.cap -eq $cap -and $_.cache_slots -eq $slots } | Select-Object -Last 1
        }
    }
    $receipt = [ordered]@{
        schema = 'mnemosyne-bc01-a002-positional-cold-h-receipt-v1'
        campaign = 'ginger-kitsune-odin-lab-v01'
        package = 'Orraea-Odin/mnemosyne-bc01'
        attempt = 'mnemosyne-bc01-a002'
        authority = 'proposed'
        status = 'completed'
        scientific_qualification = 'HOLD'
        review_kind = 'single-agent engineering verification'
        compiler = 'Odin dev-2026-12'
        build_flags = @('-o:speed', '-microarch:native', '-vet', '-vet-packages:mnemosyne_bc01', 'bounds checks ON')
        custody = [ordered]@{
            cbwa_a007_manifest_sha256 = $FinalFrozen.cbwa_manifest_sha256
            cbwa_a007_source_count = $FinalFrozen.cbwa_source_count
            a001_manifest_sha256 = $FinalFrozen.a001_manifest_sha256
            a001_artifact_count = $FinalFrozen.a001_artifact_count
            a001_binary_sha256 = $FinalFrozen.a001_test_binary_sha256
            a009_inputs = $inputPins
            frozen_inputs_unchanged_pre_and_post = $true
        }
        test_gates = [ordered]@{
            a001_regression_binary_tests = 7
            combined_source_tests = 13
            all_tests_passed = $true
            all_a009_layouts_exact_trace_parity = $true
            all_cache_modes_zero_warm_query_allocations = $true
            all_tamper_probes_fail_closed_and_files_delete = $true
            native_cbwa_three_generation_handoff_and_refusals = $true
        }
        wire_interpretation = 'Frozen a009 chunks use SHA-256(chunk_header[0:24] || payload). The requested [0:32] range includes 8 bytes of the digest field and is self-referential; a002 follows the actual a009 encoder and existing a001 validator.'
        reader_open_contract = [ordered]@{
            positional_api = 'Windows OVERLAPPED ReadFile'
            mmap = $false
            chunk_payload_bytes_read_at_open = 0
            open_reads = @('144-byte File_Header', '160-byte native cbwa.Sealed_Gen_Envelope', 'EOF index header and digest table')
            open_sha_checks = 3
            exact_file_length_and_index_eof_enforced = $true
            cbwa_types_redeclared = $false
        }
        query_contract = [ordered]@{
            chunks_verified_before_cache_admission = $true
            failed_cache_fill_invalidates_slot = $true
            uncached_mode_uses_preallocated_scratch = $true
            cache_modes = @(0, 4, 16, 32)
            counters = 'File-API bytes returned; the Windows OS cache may satisfy them; not physical-device bytes.'
            fixture_ingest_counters_excluded_from_router_and_oracle = $true
        }
        a009_layout_results = $layoutRows
        cache_sweeps = $cacheRows
        decision_trace_sha256 = $ExpectedTraceSha
        benchmark_repetitions_for_determinism = 2
        output_test_binary = 'G:/mnemosyne-bc01-target/mnemosyne_bc01_a002_test.exe'
        output_bench_binary = 'G:/mnemosyne-bc01-target/mnemosyne_bc01_a002_bench.exe'
    }
    $receiptJson = (ConvertTo-Json -InputObject $receipt -Depth 16 -Compress) + "`n"
    $receipt2 = [ordered]@{}
    foreach ($key in $receipt.Keys) { $receipt2[$key] = $receipt[$key] }
    $rows2 = Get-CanonicalRows $benchRuns[1]
    $receipt2.a009_layout_results = @($rows2 | Where-Object { $_.cache_slots -eq 0 })
    $cacheRows2 = @()
    foreach ($cap in @(1024, 4096)) {
        foreach ($slots in @(0, 4, 16, 32)) {
            $cacheRows2 += $rows2 | Where-Object { $_.cap -eq $cap -and $_.cache_slots -eq $slots } | Select-Object -Last 1
        }
    }
    $receipt2.cache_sweeps = $cacheRows2
    $receiptJson2 = (ConvertTo-Json -InputObject $receipt2 -Depth 16 -Compress) + "`n"
    if ($receiptJson -cne $receiptJson2) { throw 'Full canonical receipt changed between independent benchmark runs' }
    $receiptRun1Sha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($receiptJson))).ToLowerInvariant()
    $receiptRun2Sha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($receiptJson2))).ToLowerInvariant()
    Write-Utf8NoBom $ReceiptPath $receiptJson
    $receiptSha = Get-Sha256 $ReceiptPath
    if ($receiptSha -ne $receiptRun1Sha) { throw 'Written canonical receipt hash differs from deterministic serialization' }
    Write-Utf8NoBom "$ReceiptPath.sha256" "$receiptSha  MNEM-BC01-A002-RECEIPT.json`n"

    $timingRows = @()
    for ($i = 0; $i -lt $benchRuns.Count; $i++) {
        foreach ($row in $benchRuns[$i]) {
            $timingRows += [ordered]@{
                run = $i + 1
                cap = $row.cap
                cache_slots = $row.cache_slots
                elapsed_ms = [Math]::Round($row.elapsed_ms, 6)
            }
        }
    }
    $timing = [ordered]@{
        schema = 'mnemosyne-bc01-a002-timing-sidecar-v1'
        timing_basis = 'Whole harness wall time, including fixture ingestion, selective router replay and exact oracle replay.'
        cache_status = 'OS-cache-eligible file-API timings; not physical cold-NVMe throughput.'
        functional_receipt_sha256 = $receiptSha
        runs = $timingRows
    }
    Write-Utf8NoBom $TimingPath ((ConvertTo-Json -InputObject $timing -Depth 8 -Compress) + "`n")

    $checkText = "canonical_rows_run1_sha256=$([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($canonicalRowsJson1))).ToLowerInvariant())`ncanonical_rows_run2_sha256=$([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($canonicalRowsJson2))).ToLowerInvariant())`nreceipt_run1_sha256=$receiptRun1Sha`nreceipt_run2_sha256=$receiptRun2Sha`nbyte_identical=true`nreceipt_sha256=$receiptSha`n"
    Write-Utf8NoBom $DeterminismPath $checkText

    $layoutTable = ($layoutRows | ForEach-Object { "| $($_.cap) | $($_.queries) | $($_.retractions) | $($_.reconstitutions) | $($_.router_total_bytes) | $($_.router_sha_checks) | $($_.oracle_total_bytes) | $($_.oracle_sha_checks) |" }) -join "`n"
    $cacheTable = ($cacheRows | ForEach-Object { "| $($_.cap) | $($_.cache_slots) | $($_.router_total_bytes) | $($_.router_sha_checks) | $($_.cache_hits) | $($_.cache_misses) | $($_.warm_query_allocations) |" }) -join "`n"
    $resultsText = @"
# MNEMOSYNE BC01 a002 Results

Disposition: completed engineering verification; scientific qualification remains HOLD.

## Frozen a009 parity

All four checked-in a009 Cold-H files replayed with 1,000/1,000 decision parity, 50 append-only retractions, 423 reconstitutions, 317 fast-safe decisions, 260 fast-unsafe decisions, and decision-trace SHA-256 `$ExpectedTraceSha`.

| Payload cap | Queries | Retractions | Reconstitutions | Router bytes | Router SHA checks | Oracle bytes | Oracle SHA checks |
|---:|---:|---:|---:|---:|---:|---:|---:|
$layoutTable

## Cache sweeps

| Payload cap | Cache slots | Router bytes | Router SHA checks | Cache hits | Cache misses | Warm allocations |
|---:|---:|---:|---:|---:|---:|---:|
$cacheTable

All cache sizes preserve the same decision trace. Increasing LRU capacity produced non-increasing router bytes and SHA checks. All modes reported zero warm query allocations. Timings are in the separate sidecar and represent OS-cache-eligible file API work, not physical-device throughput.

## Wire and custody notes

The frozen a009 chunk digest is SHA-256 over `chunk_header[0:24] || payload`; the prose request's `[0:32]` would include the stored digest itself. The implementation follows the actual frozen writer and a001 wire validator. `cbwa-v2` remains a direct read-only import; all 28 a007 sources, all a001 manifest artifacts and a009 inputs were hash-checked before and after.

The input fixture scan used to reconstruct the online observation schedule is setup-only and separately counted; it is excluded from router/oracle query totals, matching a009's accounting. Windows file-API byte counts may be satisfied by the OS cache.

No model contact, network/GPU calls, commits, pushes, or qualification promotion occurred.
"@
    Write-Utf8NoBom $ResultsPath ($resultsText + "`n")

    $post = Get-FrozenSnapshot
    if ((ConvertTo-Json -InputObject $FrozenBefore -Depth 12 -Compress) -cne (ConvertTo-Json -InputObject $post -Depth 12 -Compress)) {
        throw 'Final post-flight frozen-input comparison failed'
    }
    $BuildLines.Add('G0 postflight passed; all frozen source/artifact/fixture hashes remain unchanged.')
    $BuildLines.Add("Receipt SHA-256: $receiptSha")
    [IO.File]::WriteAllLines($BuildLogPath, $BuildLines, [System.Text.UTF8Encoding]::new($false))

    $artifactRows = [System.Collections.Generic.List[object]]::new()
    foreach ($source in Get-ChildItem -LiteralPath (Join-Path $PkgRoot 'src') -Filter '*.odin' -File) {
        Add-Artifact $artifactRows $source.FullName ("Orraea-Odin/mnemosyne-bc01/src/" + $source.Name)
    }
    Add-Artifact $artifactRows (Join-Path $PkgRoot 'bench\cold_h_a002_bench.odin') 'Orraea-Odin/mnemosyne-bc01/bench/cold_h_a002_bench.odin'
    Add-Artifact $artifactRows (Join-Path $PkgRoot 'build-a002.ps1') 'Orraea-Odin/mnemosyne-bc01/build-a002.ps1'
    Add-Artifact $artifactRows $FinalTestExe 'G:/mnemosyne-bc01-target/mnemosyne_bc01_a002_test.exe'
    Add-Artifact $artifactRows $FinalBenchExe 'G:/mnemosyne-bc01-target/mnemosyne_bc01_a002_bench.exe'
    foreach ($path in @($ReceiptPath, "$ReceiptPath.sha256", $TimingPath, $DeterminismPath, $BuildLogPath, $ResultsPath)) {
        Add-Artifact $artifactRows $path ("Orraea-Odin/mnemosyne-bc01/attempts/a002/" + [IO.Path]::GetFileName($path))
    }
    $artifactManifest = [ordered]@{
        schema = 'mnemosyne-bc01-a002-artifact-manifest-v1'
        attempt = 'mnemosyne-bc01-a002'
        authority = 'proposed'
        scientific_qualification = 'HOLD'
        hash_method = 'SHA-256 computed locally after closeout writes'
        artifacts = @($artifactRows)
    }
    Write-Utf8NoBom $ArtifactManifestPath ((ConvertTo-Json -InputObject $artifactManifest -Depth 12 -Compress) + "`n")
    $artifactManifestSha = Get-Sha256 $ArtifactManifestPath
    Write-Utf8NoBom $ArtifactManifestShaPath "$artifactManifestSha  A002-ARTIFACT-MANIFEST.json`n"

    $BuildLines.Add("Artifact manifest SHA-256: $artifactManifestSha")
    [IO.File]::WriteAllLines($BuildLogPath, $BuildLines, [System.Text.UTF8Encoding]::new($false))
    Write-Output "a002 completed. Receipt SHA-256: $receiptSha"
    Write-Output "Artifact manifest SHA-256: $artifactManifestSha"
} catch {
    $BuildLines.Add("FAILURE: $($_.Exception.Message)")
    $failurePath = Join-Path $AttemptDir 'BUILD-TEST-LOG-FAILED-001.txt'
    if (-not (Test-Path -LiteralPath $failurePath)) {
        [IO.File]::WriteAllLines($failurePath, $BuildLines, [System.Text.UTF8Encoding]::new($false))
    }
    throw
} finally {
    Pop-Location
}
