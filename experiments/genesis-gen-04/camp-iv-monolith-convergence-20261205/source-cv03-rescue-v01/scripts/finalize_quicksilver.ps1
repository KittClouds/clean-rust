$ErrorActionPreference = 'Stop'
$camp = Split-Path -Parent $PSScriptRoot
$output = 'D:\genesis-monolith-quicksilver-20261204\output'
$raw = Join-Path $camp 'evidence\raw'
$bin = Join-Path $camp 'evidence\bin'
$ledgerPath = Join-Path $camp 'receipts\resource-ledger.jsonl'

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-Relative([string]$Path) {
    $Path.Substring($camp.Length + 1).Replace('\', '/')
}

function Write-NewJson([string]$Path, $Value) {
    if (Test-Path -LiteralPath $Path) { throw "Refusing to overwrite $Path" }
    $json = ConvertTo-Json -InputObject $Value -Depth 20
    [System.IO.File]::WriteAllText($Path, $json + "`n", [System.Text.UTF8Encoding]::new($false))
}

function Get-Artifact([string]$RelativePath) {
    $full = Join-Path $camp ($RelativePath.Replace('/', '\'))
    if (!(Test-Path -LiteralPath $full -PathType Leaf)) { throw "Missing artifact $full" }
    $extension = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
    $media = switch ($extension) {
        '.md' { 'text/markdown' }
        '.json' { 'application/json' }
        '.jsonl' { 'application/x-ndjson' }
        '.log' { 'text/plain' }
        '.exe' { 'application/octet-stream' }
        default { 'text/plain' }
    }
    $class = if ($RelativePath -like '*.log') { 'log' }
        elseif ($RelativePath -eq 'QS-CLOSEOUT-V01.md') { 'summary' }
        elseif ($RelativePath -eq 'QS-05-TIMING-PROTOCOL-V01.md') { 'design' }
        elseif ($RelativePath -like '*.md' -or $RelativePath -like 'receipts/*' -or $RelativePath -like 'QS-*-MANIFEST-*.json' -or $RelativePath -eq 'QS-ARTIFACT-INDEX-V01.json') { 'receipt' }
        else { 'artifact' }
    [pscustomobject]@{
        path = $RelativePath
        bytes = (Get-Item -LiteralPath $full).Length
        sha256 = Get-Sha256 $full
        artifact_class = $class
        media_type = $media
        label = [System.IO.Path]::GetFileName($RelativePath)
    }
}

$sourceFiles = @(
    Get-ChildItem -LiteralPath (Join-Path $camp 'src') -Recurse -File
    Get-ChildItem -LiteralPath (Join-Path $camp 'tests') -Recurse -File
    Get-ChildItem -LiteralPath (Join-Path $camp 'scripts') -Recurse -File
    Get-Item -LiteralPath (Join-Path $camp 'Cargo.toml')
    Get-Item -LiteralPath (Join-Path $camp 'Cargo.lock')
    Get-Item -LiteralPath (Join-Path $camp 'build.rs')
) | Sort-Object FullName -Unique
$sourceRows = @($sourceFiles | ForEach-Object {
    [pscustomobject]@{
        path = Get-Relative $_.FullName
        bytes = $_.Length
        sha256 = Get-Sha256 $_.FullName
    }
})
$treeText = ($sourceRows | ForEach-Object { "{0}`0{1}`0{2}`n" -f $_.path, $_.bytes, $_.sha256 }) -join ''
$sha = [System.Security.Cryptography.SHA256]::Create()
$treeHash = [Convert]::ToHexString($sha.ComputeHash([System.Text.UTF8Encoding]::new($false).GetBytes($treeText))).ToLowerInvariant()
$sha.Dispose()

$dependencySpecs = @(
    @{ name = 'neon-lexical-substrate'; package = 'C:\code land\clean-rust\experiments\neon-standalone\crates\neon_lexical_substrate'; workspace = 'C:\code land\clean-rust\experiments\neon-standalone\Cargo.toml'; prefix = 'external/neon-standalone' },
    @{ name = 'phoenix-lexical-qps'; package = 'C:\code land\clean-rust\phoenix-native\crates\phoenix-lexical-qps'; workspace = 'C:\code land\clean-rust\phoenix-native\Cargo.toml'; prefix = 'external/phoenix-native' }
)
$dependencyRows = @()
foreach ($spec in $dependencySpecs) {
    $depFiles = @(Get-ChildItem -LiteralPath $spec.package -Recurse -File)
    $depRows = @($depFiles | ForEach-Object {
        $relative = $_.FullName.Substring($spec.package.Length + 1).Replace('\', '/')
        [pscustomobject]@{ path = "$($spec.prefix)/package/$relative"; bytes = $_.Length; sha256 = Get-Sha256 $_.FullName }
    })
    $workspaceFile = Get-Item -LiteralPath $spec.workspace
    $depRows += [pscustomobject]@{
        path = "$($spec.prefix)/workspace/Cargo.toml"
        bytes = $workspaceFile.Length
        sha256 = Get-Sha256 $workspaceFile.FullName
    }
    $dependencyRows += $depRows
}
$dependencyRows = @($dependencyRows | Sort-Object path)
$dependencyText = ($dependencyRows | ForEach-Object { "{0}`0{1}`0{2}`n" -f $_.path, $_.bytes, $_.sha256 }) -join ''
$sha = [System.Security.Cryptography.SHA256]::Create()
$dependencyHash = [Convert]::ToHexString($sha.ComputeHash([System.Text.UTF8Encoding]::new($false).GetBytes($dependencyText))).ToLowerInvariant()
$sha.Dispose()
$buildRows = @($sourceRows + $dependencyRows | Sort-Object path)
$buildText = ($buildRows | ForEach-Object { "{0}`0{1}`0{2}`n" -f $_.path, $_.bytes, $_.sha256 }) -join ''
$sha = [System.Security.Cryptography.SHA256]::Create()
$buildInputHash = [Convert]::ToHexString($sha.ComputeHash([System.Text.UTF8Encoding]::new($false).GetBytes($buildText))).ToLowerInvariant()
$sha.Dispose()

$execManifestPath = Join-Path $bin 'QS-EXECUTABLE-MANIFEST-V01.json'
$execManifest = Get-Content -LiteralPath $execManifestPath -Raw | ConvertFrom-Json
$sourceManifest = [pscustomobject]@{
    schema = 'genesis.monolith.quicksilver-source-manifest/v1'
    classification = 'developmental_hash_binding'
    source_root = $camp
    source_tree_algorithm = 'SHA256 over sorted UTF-8 rows: relative-path NUL bytes NUL file-SHA256 newline'
    source_tree_sha256 = $treeHash
    dependency_tree_sha256 = $dependencyHash
    build_input_tree_sha256 = $buildInputHash
    inherited_source_copy_tree_sha256 = '3a770b7f969bd1fe3d95eb91b1abdb67d856f94a905bf7cd8c7fea927984cb79'
    source_files = $sourceRows
    external_build_dependencies = $dependencyRows
    executable_manifest = [pscustomobject]@{
        path = 'evidence/bin/QS-EXECUTABLE-MANIFEST-V01.json'
        bytes = (Get-Item -LiteralPath $execManifestPath).Length
        sha256 = Get-Sha256 $execManifestPath
        executable_count = $execManifest.executables.Count
    }
    build_profile = [pscustomobject]@{
        profile = 'release'
        cargo = 'offline --locked'
        target = 'x86_64-pc-windows-msvc'
        target_root = 'D:\genesis-monolith-quicksilver-20261204\target'
    }
}
$sourceManifestPath = Join-Path $camp 'QS-SOURCE-MANIFEST-V01.json'
Write-NewJson $sourceManifestPath $sourceManifest

$ledger = @(Get-Content -LiteralPath $ledgerPath | ForEach-Object { $_ | ConvertFrom-Json })
$last = $ledger[-1]
$timingFiles = @(Get-ChildItem -LiteralPath $raw -File | Where-Object Name -Match '^QS05-(SCALE100K|LONGPROSE)-B[0-9]{2}-Q[012]\.json$')
$rawFiles = @(Get-ChildItem -LiteralPath $raw -File)
$binFiles = @(Get-ChildItem -LiteralPath $bin -File)
$selectedSource = @(
    'Cargo.toml', 'Cargo.lock', 'build.rs',
    'src/impact_direct.rs', 'src/direct_runtime.rs', 'src/impact_codec.rs', 'src/qs_access.rs',
    'src/bin/alchemist_query_bench.rs', 'src/bin/qs_longprose_bench.rs', 'src/bin/idx_anatomy.rs', 'src/bin/gen_golden.rs',
    'scripts/cartographer_atlas.py', 'scripts/run_timing_matrix.py', 'scripts/run_logged.py',
    'scripts/seal_quicksilver_binaries.py', 'scripts/finalize_quicksilver.ps1'
)
$artifactPaths = @(
    'QS-CLOSEOUT-V01.md', 'QS-SOURCE-MANIFEST-V01.json',
    'QS-00-FOUNDATION-PREFLIGHT-V01.md', 'QS-05-TIMING-PROTOCOL-V01.md',
    'receipts/resource-ledger.jsonl'
) + $selectedSource + @($rawFiles | ForEach-Object { 'evidence/raw/' + $_.Name }) + @($binFiles | ForEach-Object { 'evidence/bin/' + $_.Name })
$artifactPaths = @($artifactPaths | Select-Object -Unique | Sort-Object)
$artifactRows = @($artifactPaths | ForEach-Object { Get-Artifact $_ })

$sidecar = 'D:\genesis-monolith-nav-scrooge-20261204\output\SCALE100K-P2-atlas-reference-r01.json.postings.ig01m.bin'
$occurrences = 'D:\genesis-monolith-nav-scrooge-20261204\output\SCALE100K-P2-atlas-reference-r01.json.occurrences.ig01m.bin'
$dist = 'D:\genesis-monolith-nav-scrooge-20261204\output\POSTING-DISTRIBUTIONS-P2-r01.jsonl'
$summary = 'D:\genesis-monolith-nav-scrooge-20261204\output\POSTING-DISTRIBUTION-SUMMARY-P2-r01.json'
$sections = 'C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SECTIONS.json'
$queries = 'C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SMOKE_QUERIES.json'
$golden = 'C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\results\GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json'
$inputPaths = @($sidecar, $occurrences, $dist, $summary, $sections, $queries, $golden)
$inputRows = @($inputPaths | ForEach-Object {
    [pscustomobject]@{ path = $_; bytes = (Get-Item -LiteralPath $_).Length; sha256 = Get-Sha256 $_ }
})
$atlas = Get-Content -LiteralPath (Join-Path $raw 'QS06-CARTOGRAPHER-OFFLINE-ATLAS-V01.json') -Raw | ConvertFrom-Json
$q2 = Get-Content -LiteralPath (Join-Path $raw 'QS04-Q2-SCALE100K-COMPARE.json') -Raw | ConvertFrom-Json
$baselineQ0 = Get-Content -LiteralPath (Join-Path $raw 'QS00-Q0-SCALE100K-P2-BASELINE.json') -Raw | ConvertFrom-Json
$baselineQ1 = Get-Content -LiteralPath (Join-Path $raw 'QS00-Q1-ALCHEMIST-BASELINE.json') -Raw | ConvertFrom-Json
$sourceManifestHash = Get-Sha256 $sourceManifestPath
$index = [pscustomobject]@{
    schema = 'genesis.monolith.quicksilver-artifact-index/v1'
    classification = 'developmental_proposed_evidence'
    directive = 'MONOLITH-IV-G3-QUICKSILVER-V01'
    source_tree_sha256 = $treeHash
    dependency_tree_sha256 = $dependencyHash
    build_input_tree_sha256 = $buildInputHash
    source_manifest_sha256 = $sourceManifestHash
    frozen_population_source_sha256 = $atlas.ordered_stream.source_sha256
    predecessor_inputs = $inputRows
    exactness = [pscustomobject]@{
        golden_checks = 7120; golden_mismatches = 0
        posting_record_count = $q2.exact_information_atlas.postings.ordered_stream.record_count
        posting_record_sha256 = $q2.exact_information_atlas.postings.ordered_stream.records_sha256
        posting_exact_match = $q2.exact_information_atlas.postings.ordered_stream.exact_match
        occurrence_record_count = $q2.exact_information_atlas.occurrences.ordered_stream.record_count
        occurrence_record_sha256 = $q2.exact_information_atlas.occurrences.ordered_stream.records_sha256
        occurrence_exact_match = $q2.exact_information_atlas.occurrences.ordered_stream.exact_match
    }
    retained_bytes = [pscustomobject]@{
        Q0 = $baselineQ0.engine_live_after_capacity_treatment_bytes
        Q1 = $baselineQ1.engine_live_after_capacity_treatment_bytes
        Q2 = $q2.engine_live_after_capacity_treatment_bytes
        Q2_retained_fraction_of_Q1_saving = [math]::Round((($baselineQ0.engine_live_after_capacity_treatment_bytes - $q2.engine_live_after_capacity_treatment_bytes) / ($baselineQ0.engine_live_after_capacity_treatment_bytes - $baselineQ1.engine_live_after_capacity_treatment_bytes)), 8)
    }
    cartographer_atlas = [pscustomobject]@{
        path = 'evidence/raw/QS06-CARTOGRAPHER-OFFLINE-ATLAS-V01.json'
        sha256 = Get-Sha256 (Join-Path $raw 'QS06-CARTOGRAPHER-OFFLINE-ATLAS-V01.json')
        native_identifier_codec_authorized = $false
    }
    executable_manifest_sha256 = Get-Sha256 $execManifestPath
    resource_accounting = [pscustomobject]@{
        supervised_run_rows = $ledger.Count
        nonzero_exit_rows = @($ledger | Where-Object exit_code -ne 0).Count
        last_cumulative_supervised_seconds = [math]::Round($last.cumulative_seconds_after, 3)
        peak_job_commit_bytes = ($ledger | Measure-Object job_peak_commit_bytes -Maximum).Maximum
        peak_sampled_disk_growth_bytes = ($ledger | Measure-Object disk_growth_peak_sampled_bytes -Maximum).Maximum
        peak_sampled_output_growth_bytes = ($ledger | Measure-Object output_growth_peak_sampled_bytes -Maximum).Maximum
        stop_trigger_count = @($ledger | Where-Object stop_reason).Count
        disk_and_output_thresholds_are_sampled_early_stop_safeguards = $true
    }
    timing_artifact_count = $timingFiles.Count
    artifacts = $artifactRows
}
$indexPath = Join-Path $camp 'QS-ARTIFACT-INDEX-V01.json'
Write-NewJson $indexPath $index
$artifactRows += Get-Artifact 'QS-ARTIFACT-INDEX-V01.json'

$mainArtifacts = @($artifactRows | ForEach-Object {
    [pscustomobject]@{ path = $_.path; artifact_class = $_.artifact_class; media_type = $_.media_type; label = $_.label }
})
$main = [pscustomobject]@{
    campaign = 'genesis-camp-iv'
    run_slug = 'quicksilver-cartographer-offline-20261204-v01'
    title = 'MONOLITH IV-G3 · Quicksilver and Cartographer Offline Atlas'
    summary = 'Completed developmental Q0/Q1/Q2 comparison and exact direct-palette treatment. Q2 matched the 7,120-check golden and independent ordered posting/occurrence references, retained 98.3323% of the Alchemist memory saving, but did not establish a general-purpose latency rescue. Cartographer work is a verified offline cost atlas only; no native identifier codec was implemented.'
    status = 'succeeded'
    config_sha256 = [pscustomobject]@{
        source_tree = $treeHash
        dependency_tree = $dependencyHash
        foundation_preflight = Get-Sha256 (Join-Path $camp 'QS-00-FOUNDATION-PREFLIGHT-V01.md')
        timing_protocol = Get-Sha256 (Join-Path $camp 'QS-05-TIMING-PROTOCOL-V01.md')
        closeout = Get-Sha256 (Join-Path $camp 'QS-CLOSEOUT-V01.md')
        cartographer_atlas = $index.cartographer_atlas.sha256
    }
    source_sha256 = [pscustomobject]@{
        population_source = $atlas.ordered_stream.source_sha256
        ordered_posting_records = $atlas.ordered_stream.ordered_record_sha256
        posting_sidecar_file = $atlas.ordered_stream.sha256
        occurrence_records = $q2.exact_information_atlas.occurrences.ordered_stream.records_sha256
        golden_input = ($inputRows | Where-Object path -eq $golden).sha256
        longprose_sections = ($inputRows | Where-Object path -eq $sections).sha256
        longprose_queries = ($inputRows | Where-Object path -eq $queries).sha256
    }
    provenance = [pscustomobject]@{ produced_by = [pscustomobject]@{ label = 'Codex Phae'; basis = 'manifest_declared' }; retention = 'metadata_only' }
    review = [pscustomobject]@{ kind = 'ai_only'; reviewers = @('Codex Phae') }
    tags = @('genesis','camp-iv','monolith','quicksilver','cartographer-offline','developmental','exact-compression','memory-specialized','latency-rescue-unresolved','metadata-only')
    artifacts = $mainArtifacts
}
$mainPath = Join-Path $camp 'LIBRARY-REGISTRATION-QUICKSILVER-V01.json'
Write-NewJson $mainPath $main

$failed = @(
    @{ slug='quicksilver-failed-q00-q1-path-r01-20261204'; title='Q1 baseline path invocation'; log='QS00-Q1-ALCHEMIST-BASELINE.log'; summary='Initial reference invocation exited 2 because the manifest was supplied as a working-directory-relative path. The retry using the campaign manifest path succeeded; no scientific comparison was performed by this failed invocation.' },
    @{ slug='quicksilver-failed-q02-unit-r01-20261204'; title='Initial Q2 codec unit test'; log='QS02-Q2-UNIT.log'; summary='Initial malformed-input test exited 101 because its test fixture corrupted the declared width rather than creating the intended invalid local identifier. The fixture was corrected; focused controls and the full library suite subsequently passed.' },
    @{ slug='quicksilver-failed-qs05-longprose-helper-r01-20261204'; title='LONGPROSE harness compile check'; log='QS05-LONGPROSE-CHECK.log'; summary='The first harness check exited 101 on a Rust lifetime issue in the fixed query-plan helper. The helper was repaired before the six-block LONGPROSE matrix; the failed check is retained.' },
    @{ slug='quicksilver-failed-qs06-atlas-r01-20261204'; title='Cartographer atlas parser attempt R01'; log='QS06-CARTOGRAPHER-ATLAS.log'; summary='The first offline parser attempt exited 1 on a missing closing parenthesis in the result print call. No atlas result was emitted; the parser was corrected.' },
    @{ slug='quicksilver-failed-qs06-atlas-r02-20261204'; title='Cartographer atlas parser attempt R02'; log='QS06-CARTOGRAPHER-ATLAS-R02.log'; summary='The second offline parser attempt exited 1 because it assumed varint term descriptors. The frozen writer uses fixed-width descriptor fields. The parser was aligned to the source contract, and R03 reconciled the complete stream.' },
    @{ slug='quicksilver-failed-exe-seal-r01-20261204'; title='Arm executable-sealing attempt R01'; log='QS-EXECUTABLE-SEAL-R01.log'; summary='The first executable identity sealing pass exited 1 when the allocation-census binary lacked its required ig01m_instrument feature. Two timing binaries were copied before the failure and remain preserved. R02 used the correct per-binary feature map and completed.' }
)
foreach ($item in $failed) {
    $failedPath = Join-Path $camp ("LIBRARY-REGISTRATION-FAILED-{0}.json" -f ($item.slug -replace '^quicksilver-failed-', ''))
    $failedArtifacts = @(
        [pscustomobject]@{ path = 'evidence/raw/' + $item.log; artifact_class = 'log'; media_type = 'text/plain'; label = 'Failed attempt log' },
        [pscustomobject]@{ path = 'receipts/resource-ledger.jsonl'; artifact_class = 'receipt'; media_type = 'application/x-ndjson'; label = 'Complete supervised resource ledger' }
    )
    $failedRun = [pscustomobject]@{
        campaign = 'genesis-camp-iv'; run_slug = $item.slug
        title = "MONOLITH Quicksilver · Failed attempt · $($item.title)"
        summary = $item.summary; status = 'failed'
        config_sha256 = [pscustomobject]@{ resource_ledger = Get-Sha256 $ledgerPath; source_tree = $treeHash }
        source_sha256 = [pscustomobject]@{ source_manifest = $sourceManifestHash }
        provenance = [pscustomobject]@{ produced_by = [pscustomobject]@{ label = 'Codex Phae'; basis = 'manifest_declared' }; retention = 'metadata_only' }
        review = [pscustomobject]@{ kind = 'ai_only'; reviewers = @('Codex Phae') }
        tags = @('genesis','camp-iv','quicksilver','failed-attempt','developmental','metadata-only')
        artifacts = $failedArtifacts
    }
    Write-NewJson $failedPath $failedRun
}

Write-Output "source_tree_sha256=$treeHash"
Write-Output "source_files=$($sourceRows.Count) indexed_artifacts=$($artifactRows.Count) timing_files=$($timingFiles.Count) failed_manifests=$($failed.Count)"
Write-Output "ledger_rows=$($ledger.Count) nonzero_exits=$(@($ledger | Where-Object exit_code -ne 0).Count) supervised_seconds=$([math]::Round($last.cumulative_seconds_after,3))"
