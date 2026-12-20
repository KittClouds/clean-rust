param(
    [string]$CampaignRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$campaign = [System.IO.Path]::GetFullPath($CampaignRoot)
$manifestPath = Join-Path $campaign 'LIBRARY-REGISTRATION-CARTOGRAPHER-CONTINUATION-V01.json'
$selected = [System.Collections.Generic.List[string]]::new()

$rootDocuments = @(
    'CT-00-FOUNDATION-PREFLIGHT-V01.md',
    'CT-05-TIMING-PROTOCOL-V01.md',
    'CT-05-TIMING-PROTOCOL-ADDENDUM-V01.md',
    'CT-NATIVE-CLOSEOUT-V01.md',
    'CT-NATIVE-CLOSEOUT-ADDENDUM-V01.md'
)
foreach ($relative in $rootDocuments) {
    $selected.Add((Join-Path $campaign $relative))
}

$selected.AddRange([string[]](Get-ChildItem (Join-Path $campaign 'receipts') -File -Recurse | ForEach-Object FullName))
$selected.AddRange([string[]](Get-ChildItem (Join-Path $campaign 'evidence\raw') -File -Recurse | ForEach-Object FullName))
$selected.AddRange([string[]](Get-ChildItem (Join-Path $campaign 'evidence\bin') -File -Recurse | ForEach-Object FullName))
$selected.AddRange([string[]](Get-ChildItem (Join-Path $campaign 'qualification') -File -Recurse | ForEach-Object FullName))
$selected.AddRange([string[]](Get-ChildItem (Join-Path $campaign 'scripts') -File -Recurse | ForEach-Object FullName))
foreach ($sourceTree in @('source-ct0-reference', 'source-ct1-candidate')) {
    $selected.AddRange([string[]](Get-ChildItem (Join-Path $campaign $sourceTree) -File -Recurse | ForEach-Object FullName))
}

$artifactRows = [System.Collections.Generic.List[object]]::new()
$seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($fullPath in $selected) {
    $resolved = [System.IO.Path]::GetFullPath($fullPath)
    if (-not $resolved.StartsWith($campaign + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Artifact escaped campaign root: $resolved"
    }
    $relative = $resolved.Substring($campaign.Length + 1).Replace('\', '/')
    if ($relative -eq 'LIBRARY-REGISTRATION-CARTOGRAPHER-CONTINUATION-V01.json') { continue }
    if ($relative -match '(^|/)(target|private|holdout|sealed)(/|$)|(^|/)seal[^/]*$') { continue }
    if (-not $seen.Add($relative)) { continue }
    if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) { throw "Artifact missing: $relative" }

    $extension = [System.IO.Path]::GetExtension($resolved).ToLowerInvariant()
    $mediaType = switch ($extension) {
        '.md' { 'text/markdown'; break }
        '.json' { 'application/json'; break }
        '.jsonl' { 'application/x-ndjson'; break }
        '.log' { 'text/plain'; break }
        '.exe' { 'application/octet-stream'; break }
        '.rs' { 'text/plain'; break }
        '.toml' { 'text/plain'; break }
        '.lock' { 'text/plain'; break }
        '.ps1' { 'text/plain'; break }
        '.py' { 'text/plain'; break }
        default { 'application/octet-stream' }
    }
    $artifactClass = if ($extension -in @('.md')) { 'summary' } elseif ($relative -match '(^|/)(receipts|continuation)(/|$)|ledger|closeout|summary|handoff|preflight|lock') { 'receipt' } else { 'artifact' }
    $artifactRows.Add([pscustomobject]@{
        path = $relative
        artifact_class = $artifactClass
        media_type = $mediaType
        label = "Metadata-only lineage: $relative"
    })
}

$manifest = [ordered]@{
    campaign = 'genesis-camp-iv'
    run_slug = 'cartographer-native-ef-20261205-v01'
    title = 'MONOLITH IV-G3B · Cartographer — Native Exact Elias-Fano Continuation'
    summary = 'Append-only continuation of the frozen CT1 Cartographer result. Supplemental EF boundary controls (7/7) and sparse unsorted external-identity probe (1/1) passed. The CT-06 structural handoff reconciles explicit word-aligned identifier modeling against the measured full-engine allocation. Existing timing was not repeated; select/seek treatments remain unsupported by observed native access calls. Developmental, metadata-only evidence; no promotion.'
    status = 'succeeded'
    config_sha256 = [ordered]@{
        owner_directive = '138b4722a368a8a21cdc3c7880922fa9f700e05bdb67b55c707b2ea80a373bc1'
        frozen_pre_timing_lock = '2dd543db9f724b367a83797a2b921a287bc8c5661c1730f3fb13fbf36ccc218b'
        ct0_source_tree = 'db19591e6427711f43a423f80f42d82ccda6728e6f3caebc7fa70965d9f485b9'
        ct1_source_tree = 'b7011582d05a47ee1dcddf48bb5ad035a391bad2c84acc2ea01450383039bb7e'
        ct06_atlas_handoff = '1a272764a6d4c7db4cf058238afa299e4596f9397a4dc81832e2116ea8ca9994'
    }
    source_sha256 = [ordered]@{
        p2_population_source = '76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef'
        p2_ordered_posting_records = 'eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe'
        p2_ordered_occurrence_records = '82fc377f6c6df792e5e1e6bbbce7ff01561a8d692ba2399404db94ec10d38552'
        scale100k_posting_distributions = '668a3912444efa836ef098c3f658787e234c3ebef129c3d0c4adeacfe6379ffb'
        p2_posting_sidecar_file = '3272bc94ea2492b811f6f54cf9417d21c5209842f73a4a8ec01463a4f078345e'
    }
    provenance = [ordered]@{
        produced_by = [ordered]@{ label = 'Codex Phae'; basis = 'manifest_declared' }
        retention = 'metadata_only'
    }
    review = [ordered]@{ kind = 'ai_only'; reviewers = @('Codex Phae') }
    tags = @('genesis', 'camp-iv', 'monolith', 'cartographer', 'exact-ef', 'developmental', 'append-only', 'metadata-only')
    artifacts = @($artifactRows)
}

$json = $manifest | ConvertTo-Json -Depth 12
[System.IO.File]::WriteAllText($manifestPath, $json, [System.Text.UTF8Encoding]::new($false))
Write-Output "Wrote metadata-only manifest with $($artifactRows.Count) artifacts: $manifestPath"
