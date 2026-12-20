param(
    [string]$WorkspaceRoot = 'C:\code land\clean-rust'
)

$ErrorActionPreference = 'Stop'
$attempt = Join-Path $WorkspaceRoot 'Orraea-Odin\mnemosyne-bc01\attempts\a002'
$sourceManifestPath = Join-Path $attempt 'A002-ARTIFACT-MANIFEST.json'
$revisionPath = Join-Path $attempt 'A002-ARTIFACT-MANIFEST-REVISION-02.json'
$revisionShaPath = "$revisionPath.sha256"
$notePath = Join-Path $attempt 'CLOSEOUT-CORRECTION-001.md'
$generatorPath = Join-Path $WorkspaceRoot 'Orraea-Odin\mnemosyne-bc01\build-a002-manifest-revision02.ps1'
$snapshotPath = Join-Path $attempt 'BUILD-A002-SCRIPT-V1-PRE-CORRECTION.ps1'

if ((Test-Path -LiteralPath $revisionPath) -or (Test-Path -LiteralPath $revisionShaPath)) {
    throw 'Revision 02 already exists; refusing to overwrite append-only closeout artifacts.'
}

function Resolve-ArtifactPath([string]$RelativePath) {
    if ($RelativePath.StartsWith('G:/')) {
        return $RelativePath -replace '^G:/', 'G:\'
    }
    return Join-Path $WorkspaceRoot ($RelativePath -replace '/', '\')
}

function New-ArtifactRow([string]$RelativePath) {
    $full = Resolve-ArtifactPath $RelativePath
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        throw "Required artifact is missing: $RelativePath"
    }
    $item = Get-Item -LiteralPath $full
    $digest = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
    return [ordered]@{ path = $RelativePath; bytes = [long]$item.Length; sha256 = $digest }
}

$old = Get-Content -LiteralPath $sourceManifestPath -Raw | ConvertFrom-Json
$rows = [System.Collections.Generic.List[object]]::new()
foreach ($artifact in $old.artifacts) {
    $rows.Add((New-ArtifactRow $artifact.path))
}

$additional = @(
    'Orraea-Odin/mnemosyne-bc01/attempts/a002/A002-ARTIFACT-MANIFEST.json',
    'Orraea-Odin/mnemosyne-bc01/attempts/a002/A002-ARTIFACT-MANIFEST.json.sha256',
    'Orraea-Odin/mnemosyne-bc01/attempts/a002/BUILD-A002-SCRIPT-V1-PRE-CORRECTION.ps1',
    'Orraea-Odin/mnemosyne-bc01/attempts/a002/CLOSEOUT-CORRECTION-001.md',
    'Orraea-Odin/mnemosyne-bc01/build-a002-manifest-revision02.ps1'
)
foreach ($path in $additional) {
    $rows.Add((New-ArtifactRow $path))
}

$manifest = [ordered]@{
    schema = 'mnemosyne-bc01-a002-artifact-manifest-v2'
    attempt = 'mnemosyne-bc01-a002'
    revision = 2
    supersedes = 'A002-ARTIFACT-MANIFEST.json (retained; its final-build-log entry reflects the pre-append version)'
    authority = 'proposed'
    scientific_qualification = 'HOLD'
    correction_scope = 'artifact-manifest closeout only; no experiment rerun or result modification'
    hash_method = 'SHA-256 computed locally after all listed artifact writes'
    self_hash_excluded = $true
    artifacts = @($rows)
}
$json = (ConvertTo-Json -InputObject $manifest -Depth 12 -Compress) + "`n"
$utf8 = [System.Text.UTF8Encoding]::new($false)
[IO.File]::WriteAllText($revisionPath, $json, $utf8)
$digest = (Get-FileHash -LiteralPath $revisionPath -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText($revisionShaPath, "$digest  A002-ARTIFACT-MANIFEST-REVISION-02.json`n", $utf8)
Write-Output "Revision 02 SHA-256: $digest"
Write-Output "Bound artifacts: $($rows.Count)"
