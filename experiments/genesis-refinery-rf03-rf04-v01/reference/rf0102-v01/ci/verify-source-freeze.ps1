$ErrorActionPreference = 'Stop'

$workspace = Split-Path -Parent $PSScriptRoot
$repoRoot = (Resolve-Path (Join-Path $workspace '..\..')).Path
$manifestPath = Join-Path $workspace 'FREEZE_MANIFEST_V01.json'
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json

if (-not $manifest.all_modules_byte_identical -or $manifest.modules.Count -ne 13) {
    throw 'Frozen source manifest does not declare the expected 13 byte-identical modules.'
}

foreach ($module in $manifest.modules) {
    $leaf = Split-Path -Leaf $module.path
    $source = Join-Path (Join-Path $repoRoot $manifest.source_tree) $leaf
    $extracted = Join-Path $workspace $module.extracted_path
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "Frozen source file is missing: $source"
    }
    if (-not (Test-Path -LiteralPath $extracted -PathType Leaf)) {
        throw "Extracted source file is missing: $extracted"
    }

    $sourceHash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()
    $extractedHash = (Get-FileHash -LiteralPath $extracted -Algorithm SHA256).Hash.ToLowerInvariant()
    $hashesMatch = ($sourceHash -eq $module.source_sha256.ToLowerInvariant()) -and ($extractedHash -eq $module.extracted_sha256.ToLowerInvariant()) -and ($sourceHash -eq $extractedHash)
    if (-not $hashesMatch) {
        throw "Frozen source hash mismatch: $($module.path)"
    }
}

Write-Output "Frozen source verification passed: $($manifest.modules.Count) modules byte-identical."
