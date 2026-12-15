<#
.SYNOPSIS
  Validates CMM-01 metadata-only Library manifests; dry-run by default.

.DESCRIPTION
  Verifies every listed artifact against the attempt's immutable SHA-256
  inventory, prints the values for review, and optionally submits manifests
  through the local V03 CLI. No credentials are read or printed.

  Run with no switches for validation only. Use -Register only when the local
  Library service is available and the intended Worker route is authorized.
#>
param([switch]$Register)

$ErrorActionPreference = 'Stop'
$campaignRoot = [IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')
$registrationRoot = Join-Path $campaignRoot 'registrations'
$kammi = 'C:\Program Files\KammiV3\local-agent-v03\kammi.exe'
$attempts = @{
    'a2-assoc-recall-resource-calibration-20261212-01' = 'artifacts\stage-a\associative-recall-cpu-v01'
    'a3-associative-recall-reduced-screen-20261212-01' = 'artifacts\stage-a\associative-recall-cpu-v02'
}

if (-not (Test-Path -LiteralPath $registrationRoot -PathType Container)) {
    throw "Registration folder is missing: $registrationRoot"
}

if ($Register) {
    if (-not (Test-Path -LiteralPath $kammi -PathType Leaf)) {
        throw "Local V03 CLI is missing: $kammi"
    }
    & $kammi library doctor
    if ($LASTEXITCODE -ne 0) {
        throw 'Local Library doctor failed; no registration was submitted.'
    }
}

$manifests = Get-ChildItem -LiteralPath $registrationRoot -Filter '*.json' -File |
    Sort-Object Name
if ($manifests.Count -ne 2) {
    throw "Expected exactly two frozen attempt manifests; found $($manifests.Count)."
}

foreach ($manifestFile in $manifests) {
    $manifest = Get-Content -LiteralPath $manifestFile.FullName -Raw | ConvertFrom-Json
    if (-not $attempts.ContainsKey($manifest.run_slug)) {
        throw "Unknown run slug in $($manifestFile.Name): $($manifest.run_slug)"
    }

    $attemptRoot = [IO.Path]::GetFullPath((Join-Path $campaignRoot $attempts[$manifest.run_slug])).TrimEnd('\')
    $inventoryPath = Join-Path $attemptRoot 'artifact-manifest.json'
    $inventory = Get-Content -LiteralPath $inventoryPath -Raw | ConvertFrom-Json
    $expected = @{}
    foreach ($record in $inventory.files) {
        $expected[$record.path.Replace('\', '/').ToLowerInvariant()] = $record
    }

    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    [long]$totalBytes = 0
    foreach ($artifact in $manifest.artifacts) {
        $fullPath = [IO.Path]::GetFullPath((Join-Path $manifestFile.DirectoryName $artifact.path))
        if (-not $fullPath.StartsWith($campaignRoot + '\', [StringComparison]::OrdinalIgnoreCase)) {
            throw "Artifact escapes the campaign root: $($artifact.path)"
        }
        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            throw "Artifact is missing: $($artifact.path)"
        }
        if (-not $seen.Add($fullPath)) {
            throw "Duplicate artifact path: $($artifact.path)"
        }

        $relative = $fullPath.Substring($attemptRoot.Length + 1).Replace('\', '/').ToLowerInvariant()
        $file = Get-Item -LiteralPath $fullPath
        $sha = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($relative -ne 'artifact-manifest.json') {
            if (-not $expected.ContainsKey($relative)) {
                throw "Artifact is absent from the frozen inventory: $relative"
            }
            $record = $expected[$relative]
            if ($sha -ne $record.sha256 -or $file.Length -ne $record.bytes) {
                throw "Artifact differs from frozen inventory: $relative"
            }
        }
        $totalBytes += $file.Length
        '{0}  {1}' -f $sha, $relative
    }

    if ($manifest.artifacts.Count -ne ($inventory.file_count + 1)) {
        throw "Manifest does not enumerate the full attempt inventory: $($manifest.run_slug)"
    }

    "VALIDATED {0}: status={1}; artifacts={2}; bytes={3}" -f `
        $manifest.run_slug, $manifest.status, $manifest.artifacts.Count, $totalBytes

    if ($Register) {
        & $kammi library register --manifest $manifestFile.FullName
        if ($LASTEXITCODE -ne 0) {
            throw "Library registration failed for $($manifest.run_slug)."
        }
    }
}

if (-not $Register) {
    'Dry run only. No Library writes were attempted.'
}
