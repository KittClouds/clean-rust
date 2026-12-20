$ErrorActionPreference = 'Stop'

$workspaceRoot = Split-Path -Parent $PSCommandPath
$outputPath = Join-Path $workspaceRoot 'RECOVERY-INVENTORY-v01.json'
if (Test-Path -LiteralPath $outputPath) {
    throw "Preserving existing output; use a new inventory version: $outputPath"
}

$releaseRoots = @(
    'C:\phoenix-target-overgraph\ff-ub-48-20261018-v02',
    'C:\phoenix-target-overgraph\ff-ub-49-20261018-v01',
    'C:\phoenix-target-overgraph\ff-ub-50-20261018-v01',
    'C:\phoenix-target-overgraph\ff-ub-51-20261018-v01',
    'C:\phoenix-target-overgraph\ff-ub-52-20261018-v01',
    'C:\phoenix-target-overgraph\ff-ub-53-20261018-v02'
)

$releaseResults = foreach ($releaseRoot in $releaseRoots) {
    if (-not (Test-Path -LiteralPath $releaseRoot -PathType Container)) {
        throw "Authoritative release directory is missing: $releaseRoot"
    }

    $rootFull = [System.IO.Path]::GetFullPath($releaseRoot).TrimEnd('\')
    $manifestPath = Join-Path $rootFull 'RUN-MANIFEST.json'
    $identityPath = Join-Path $rootFull 'RELEASE-IDENTITY.json'
    $manifest = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
    $releaseIdentity = Get-Content -Raw -LiteralPath $identityPath | ConvertFrom-Json
    $manifestHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $manifestPath).Hash.ToLowerInvariant()
    $identityHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $identityPath).Hash.ToLowerInvariant()
    $manifestBound = $manifestHash -eq $releaseIdentity.run_manifest_sha256.ToLowerInvariant()
    $sealedPathBound = [System.StringComparer]::OrdinalIgnoreCase.Equals(
        [System.IO.Path]::GetFullPath($releaseIdentity.sealed_path).TrimEnd('\'),
        $rootFull
    )

    $fileResults = foreach ($entry in $manifest.files.PSObject.Properties) {
        $relativePath = $entry.Name.Replace('/', '\')
        $filePath = [System.IO.Path]::GetFullPath((Join-Path $rootFull $relativePath))
        $rootPrefix = $rootFull + '\'
        if (-not $filePath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Manifest path escapes release root: $($entry.Name)"
        }

        $expectedHash = ([string]$entry.Value).ToLowerInvariant()
        if (-not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
            [pscustomobject]@{
                path = $entry.Name
                expected_sha256 = $expectedHash
                actual_sha256 = $null
                bytes = $null
                status = 'MISSING'
            }
            continue
        }

        $actualHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $filePath).Hash.ToLowerInvariant()
        [pscustomobject]@{
            path = $entry.Name
            expected_sha256 = $expectedHash
            actual_sha256 = $actualHash
            bytes = (Get-Item -LiteralPath $filePath).Length
            status = if ($actualHash -eq $expectedHash) { 'MATCH' } else { 'MISMATCH' }
        }
    }

    $actualRelative = @(Get-ChildItem -LiteralPath $rootFull -File -Recurse -Force | ForEach-Object {
        $_.FullName.Substring($rootFull.Length + 1).Replace('\', '/')
    })
    $listedRelative = @($manifest.files.PSObject.Properties | ForEach-Object { $_.Name })
    $controlFiles = @('RUN-MANIFEST.json', 'RELEASE-IDENTITY.json')
    $unlisted = @($actualRelative | Where-Object { $_ -notin $listedRelative -and $_ -notin $controlFiles })
    $missing = @($fileResults | Where-Object { $_.status -eq 'MISSING' } | ForEach-Object { $_.path })
    $mismatched = @($fileResults | Where-Object { $_.status -eq 'MISMATCH' } | ForEach-Object { $_.path })
    $bytesHashed = [long](($fileResults | Where-Object { $null -ne $_.bytes } | Measure-Object -Property bytes -Sum).Sum)

    [pscustomobject]@{
        release_identity = $releaseIdentity.identity
        release_root = $rootFull
        manifest_identity = $manifest.identity
        run_status = $manifest.status
        protected_evaluation_opened = $manifest.protected_evaluation_opened
        manifest_sha256 = $manifestHash
        manifest_binding_status = if ($manifestBound) { 'MATCH' } else { 'MISMATCH' }
        release_identity_sha256 = $identityHash
        sealed_path_binding_status = if ($sealedPathBound) { 'MATCH' } else { 'MISMATCH' }
        expected_entry_count = $fileResults.Count
        actual_entry_count = @($fileResults | Where-Object { $_.status -eq 'MATCH' }).Count
        expected_payload_bytes = $bytesHashed
        missing_paths = $missing
        mismatched_paths = $mismatched
        unexpected_paths = $unlisted
        files = @($fileResults)
        status = if ($manifestBound -and $sealedPathBound -and $missing.Count -eq 0 -and $mismatched.Count -eq 0 -and $unlisted.Count -eq 0) { 'PASS' } else { 'FAIL' }
    }
}

$overallPass = @($releaseResults | Where-Object { $_.status -ne 'PASS' }).Count -eq 0
$document = [ordered]@{
    schema = 'FF_UB_RESCUE_RECOVERY_INVENTORY_V01'
    campaign = 'ff-ub-rescue-50-53-r01'
    observed_at_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    workspace = $workspaceRoot
    method = 'SHA-256 every manifest-listed file; bind each RUN-MANIFEST.json through RELEASE-IDENTITY.json; compare complete file census. Artifact payloads were hashed as bytes and not parsed.'
    protected_evaluation_opened_by_this_audit = $false
    model_tokenizer_cuda_contact = $false
    releases = @($releaseResults)
    status = if ($overallPass) { 'PASS_ALL_RELEASE_INVENTORIES' } else { 'FAIL_PRESERVED_FOR_REVIEW' }
}

$json = ConvertTo-Json -InputObject $document -Depth 10
[System.IO.File]::WriteAllText($outputPath, $json, [System.Text.UTF8Encoding]::new($false))
Write-Output $outputPath
