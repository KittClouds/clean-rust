[CmdletBinding()]
param(
    [string] $OutputPath
)

$ErrorActionPreference = 'Stop'
$attemptRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path (Join-Path $attemptRoot '..\..')).Path
$parentManifestPath = Join-Path $attemptRoot 'reference\parent-reports\POLISH-RELEASE-MANIFEST-V01.json'
$parentWorkspace = Join-Path $attemptRoot 'reference\parent-workspace'
$candidateWorkspace = Join-Path $attemptRoot 'workspace'
$freezeManifestPath = Join-Path $attemptRoot 'reference\FREEZE_MANIFEST_V01.json'
$originalStandalone = Join-Path $repoRoot 'experiments\genesis-standalone-v01'
$outputPath = if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    Join-Path $attemptRoot 'receipts\SLIPSTREAM-REFERENCE-AND-PREFLIGHT-V01.json'
} else {
    [IO.Path]::GetFullPath($OutputPath)
}

function Get-Sha256([string] $Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-RelativeFiles([string] $Base) {
    $prefix = $Base.TrimEnd('\') + '\'
    Get-ChildItem -LiteralPath $Base -File -Recurse -Force | ForEach-Object {
        [pscustomobject]@{
            path = $_.FullName.Substring($prefix.Length).Replace('\', '/')
            bytes = [Int64]$_.Length
            sha256 = Get-Sha256 $_.FullName
        }
    }
}

$parentManifest = Get-Content -LiteralPath $parentManifestPath -Raw | ConvertFrom-Json
$parentManifestSha = Get-Sha256 $parentManifestPath
$parentRows = @($parentManifest.source_inventory.files)
$parentChecks = foreach ($row in $parentRows) {
    $relative = [string]$row.path
    if ($relative.StartsWith('crates/genesis-core/')) {
        $snapshotRelative = 'genesis-core/' + $relative.Substring('crates/genesis-core/'.Length)
    } elseif ($relative.StartsWith('crates/genesis-types/')) {
        $snapshotRelative = 'genesis-types/' + $relative.Substring('crates/genesis-types/'.Length)
    } else {
        $snapshotRelative = $relative
    }
    $file = Join-Path $parentWorkspace ($snapshotRelative.Replace('/', '\'))
    $exists = Test-Path -LiteralPath $file -PathType Leaf
    $hash = if ($exists) { Get-Sha256 $file } else { $null }
    [pscustomobject]@{
        path = $relative
        snapshot_path = $snapshotRelative
        expected_sha256 = [string]$row.sha256
        observed_sha256 = $hash
        expected_bytes = [Int64]$row.bytes
        observed_bytes = if ($exists) { [Int64](Get-Item -LiteralPath $file).Length } else { $null }
        matches = $exists -and ($hash -eq [string]$row.sha256) -and ((Get-Item -LiteralPath $file).Length -eq [Int64]$row.bytes)
    }
}

$candidateRows = @(Get-RelativeFiles $candidateWorkspace)
$parentByPath = @{}
foreach ($row in $parentRows) { $parentByPath[[string]$row.path] = $row }
$candidateByPath = @{}
foreach ($row in $candidateRows) { $candidateByPath[[string]$row.path] = $row }
$changed = foreach ($row in $candidateRows) {
    $path = [string]$row.path
    if ($parentByPath.ContainsKey($path) -and $row.sha256 -ne [string]$parentByPath[$path].sha256) {
        [pscustomobject]@{ path = $path; parent_sha256 = [string]$parentByPath[$path].sha256; candidate_sha256 = $row.sha256; candidate_bytes = $row.bytes }
    }
}
$added = @($candidateRows | Where-Object { -not $parentByPath.ContainsKey([string]$_.path) } | ForEach-Object { $_.path })
$removed = @($parentRows | Where-Object { -not $candidateByPath.ContainsKey([string]$_.path) } | ForEach-Object { $_.path })

$freezeManifest = Get-Content -LiteralPath $freezeManifestPath -Raw | ConvertFrom-Json
$frozenChecks = foreach ($module in $freezeManifest.modules) {
    $leaf = Split-Path -Leaf ([string]$module.path)
    $source = Join-Path (Join-Path $repoRoot ([string]$freezeManifest.source_tree)) $leaf
    $extracted = Join-Path $originalStandalone ([string]$module.extracted_path)
    $sourceExists = Test-Path -LiteralPath $source -PathType Leaf
    $extractedExists = Test-Path -LiteralPath $extracted -PathType Leaf
    $sourceHash = if ($sourceExists) { Get-Sha256 $source } else { $null }
    $extractedHash = if ($extractedExists) { Get-Sha256 $extracted } else { $null }
    [pscustomobject]@{
        source = [string]$module.path
        extracted = [string]$module.extracted_path
        expected_sha256 = [string]$module.source_sha256
        source_sha256 = $sourceHash
        extracted_sha256 = $extractedHash
        byte_identical = $sourceExists -and $extractedExists -and ($sourceHash -eq [string]$module.source_sha256) -and ($extractedHash -eq [string]$module.extracted_sha256) -and ($sourceHash -eq $extractedHash)
    }
}

$parentLock = Join-Path $parentWorkspace 'Cargo.lock'
$candidateLock = Join-Path $candidateWorkspace 'Cargo.lock'
$expectedLock = [string]($parentRows | Where-Object path -eq 'Cargo.lock' | Select-Object -First 1 -ExpandProperty sha256)
$parentLockSha = if (Test-Path -LiteralPath $parentLock -PathType Leaf) { Get-Sha256 $parentLock } else { $null }
$candidateLockSha = if (Test-Path -LiteralPath $candidateLock -PathType Leaf) { Get-Sha256 $candidateLock } else { $null }

$receipt = [ordered]@{
    schema = 'genesis.refinery.slipstream.reference-integrity/v1'
    attempt = 'genesis-refinery-polish-ii-slipstream-20261205-v01'
    protected_parent_release_manifest = [ordered]@{
        path = $parentManifestPath
        expected_sha256 = 'e063452852eccd668f62d3602964b3ada4a9b3d8d31ee85ea23ddaace282d4a7'
        observed_sha256 = $parentManifestSha
        matches = $parentManifestSha -eq 'e063452852eccd668f62d3602964b3ada4a9b3d8d31ee85ea23ddaace282d4a7'
        parent_source_inventory_expected_count = $parentRows.Count
        parent_source_inventory_verified_count = @($parentChecks | Where-Object matches).Count
        parent_source_inventory_mismatches = @($parentChecks | Where-Object { -not $_.matches })
    }
    protected_parent_lock = [ordered]@{
        expected_sha256 = $expectedLock
        parent_snapshot_sha256 = $parentLockSha
        candidate_sha256 = $candidateLockSha
        candidate_matches_parent = ($candidateLockSha -eq $expectedLock)
    }
    original_frozen_kernel = [ordered]@{
        expected_modules = 13
        verified_modules = @($frozenChecks | Where-Object byte_identical).Count
        all_verified = (@($frozenChecks).Count -eq 13) -and (@($frozenChecks | Where-Object byte_identical).Count -eq 13)
        modules = @($frozenChecks)
    }
    successor_source_delta = [ordered]@{
        parent_inventory_count = $parentRows.Count
        candidate_inventory_count = $candidateRows.Count
        modified = @($changed)
        added = $added
        removed = $removed
        lockfile_unchanged = ($candidateLockSha -eq $expectedLock)
    }
    summary = [ordered]@{
        parent_integrity_verified = (@($parentChecks | Where-Object { -not $_.matches }).Count -eq 0)
        original_thirteen_frozen_modules_verified = (@($frozenChecks).Count -eq 13) -and (@($frozenChecks | Where-Object byte_identical).Count -eq 13)
        parent_lockfile_preserved = ($candidateLockSha -eq $expectedLock)
        successor_is_byte_identical_to_parent = (@($changed).Count -eq 0) -and (@($added).Count -eq 0) -and (@($removed).Count -eq 0)
        interpretation = 'The protected parent snapshot and original frozen 13-module baseline are checked separately from authorized isolated successor changes.'
    }
}

$json = ConvertTo-Json -InputObject $receipt -Depth 12
[IO.File]::WriteAllText($outputPath, $json + "`n", [Text.UTF8Encoding]::new($false))
Write-Output "Wrote $outputPath"
Write-Output "Parent source files verified: $(@($parentChecks | Where-Object matches).Count)/$($parentRows.Count)"
Write-Output "Original frozen modules verified: $(@($frozenChecks | Where-Object byte_identical).Count)/13"
Write-Output "Candidate changed files: $(@($changed).Count); added: $($added.Count); removed: $($removed.Count)"
