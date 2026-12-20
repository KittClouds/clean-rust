$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
$out = $PSScriptRoot
$sourcePath = Join-Path $out 'A004-SOURCE-MANIFEST.json'
$sourceSidecar = "$sourcePath.sha256"
$receiptPath = Join-Path $out 'A004-RECEIPT.json'
$receiptSidecar = "$receiptPath.sha256"
$resultsPath = Join-Path $out 'RESULTS.md'
$artifactPath = Join-Path $out 'A004-ARTIFACT-MANIFEST.json'
$artifactSidecar = "$artifactPath.sha256"
$ledgerPath = Join-Path $out 'DEVELOPMENT-ITERATION-LEDGER.md'
$buildScript = Join-Path $repo 'Orraea-Odin\mnemosyne-bc01\build-a004.ps1'

function Get-Sha([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Write-Utf8([string]$Path, [string]$Text) {
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}

$source = Get-Content -LiteralPath $sourcePath -Raw | ConvertFrom-Json
$sourceRel = 'Orraea-Odin/mnemosyne-bc01/build-a004.ps1'
$sourceRow = $source.source_files | Where-Object { $_.path -eq $sourceRel }
if ($null -eq $sourceRow) { throw 'Build script missing from source manifest' }
$sourceItem = Get-Item -LiteralPath $buildScript
$sourceRow.bytes = [long]$sourceItem.Length
$sourceRow.sha256 = Get-Sha $buildScript
Write-Utf8 $sourcePath (($source | ConvertTo-Json -Depth 10 -Compress) + "`n")
$sourceHash = Get-Sha $sourcePath
Write-Utf8 $sourceSidecar "$sourceHash  A004-SOURCE-MANIFEST.json`n"

$receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
$receipt.source_manifest_sha256 = $sourceHash
Write-Utf8 $receiptPath (($receipt | ConvertTo-Json -Depth 16 -Compress) + "`n")
$receiptHash = Get-Sha $receiptPath
Write-Utf8 $receiptSidecar "$receiptHash  A004-RECEIPT.json`n"

$results = @"
# MNEMOSYNE BC-01 a004

**Disposition:** completed, proposed / `HOLD`.

- **Inherited suite:** 18/18 a001-a003 checks retained; current package suite: 24/24 passed under Odin `dev-2026-12`, `-o:speed -microarch:native -vet`, bounds checks enabled.
- **Durability:** append-only WAL frames are flushed before sealing; crash controls cover torn tails, interior corruption, orphan `.tmp`, post-rename recovery, stale WAL cleanup, and active-manifest corruption.
- **Rollover:** G0-G15 sealed across 4,096 records, reopened from the manifest, and fully replay-validated with 8 shared verified-cache slots. The fixed cache and overlay budget is 9,728 bytes across rollover.
- **Retractions:** the exact root-1 prediction moves from `4/7` to `2/5` after G2->G0 retractions. G7->G5 resumes at G5 with zero reads from G0-G4; an intra-G15 query reads zero sealed chunks. 57 bitemporal cursors match the full-replay check.
- **Hot path:** 32 tracked warm cross-generation queries allocate zero bytes; the test runner reports no leaks or bad frees.
- **Wire:** newly sealed generations pass both the a001 whole-file validator and a002 positional reader using the frozen a009 chunk digest convention.
- **Determinism:** two bench runs emitted byte-identical output (`$($receipt.determinism.functional_runner_sha256)`). OS-cache-eligible wall times are in `A004-TIMING-SIDECAR.json` and are not included in the functional receipt.

Receipt SHA-256: ``$receiptHash``  
Source manifest SHA-256: ``$sourceHash``  
Read-only a007 manifest: `25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d`

This is engineering verification for the bounded synthetic lifecycle. It is not a general safety proof or scientific qualification.
"@
Write-Utf8 $resultsPath $results

Add-Content -LiteralPath $ledgerPath -Encoding UTF8 -Value @'

### Closeout audit repair 001

- Independent hash readback found all 25 existing artifact rows and all 19 source rows matched their recorded sizes and SHA-256 digests.
- The first RESULTS.md rendering retained literal `$receiptHash` and `$sourceHash` placeholders because the PowerShell here-string escaped those variables. The generator now emits the expanded hashes; the corrected report and all dependent sidecars/manifests were regenerated without changing compiled source behavior or binaries.
- `DEVELOPMENT-ITERATION-LEDGER.md` and this repair script are included in the final artifact manifest.
- No test or benchmark was rerun for this documentation/manifest-only repair; the sealed executable hashes remain unchanged.
'@

$artifact = Get-Content -LiteralPath $artifactPath -Raw | ConvertFrom-Json
$newPaths = @(
    'Orraea-Odin/mnemosyne-bc01/attempts/a004/DEVELOPMENT-ITERATION-LEDGER.md',
    'Orraea-Odin/mnemosyne-bc01/attempts/a004/CLOSEOUT-REPAIR-001.ps1'
)
$rows = [System.Collections.Generic.List[object]]::new()
foreach ($row in $artifact.artifacts) { $rows.Add($row) }
foreach ($rel in $newPaths) {
    if ($artifact.artifacts.path -notcontains $rel) { $rows.Add([pscustomobject]@{path=$rel;bytes=0;sha256=''}) }
}
foreach ($row in $rows) {
    if ($row.path.StartsWith('G:/')) { $path = $row.path.Replace('/', '\') }
    else { $path = Join-Path $repo ($row.path.Replace('/', '\')) }
    $item = Get-Item -LiteralPath $path
    $row.bytes = [long]$item.Length
    $row.sha256 = Get-Sha $path
}
$artifact.artifacts = @($rows | Sort-Object path)
Write-Utf8 $artifactPath (($artifact | ConvertTo-Json -Depth 12 -Compress) + "`n")
$artifactHash = Get-Sha $artifactPath
Write-Utf8 $artifactSidecar "$artifactHash  A004-ARTIFACT-MANIFEST.json`n"

Write-Output "closeout repair completed: receipt=$receiptHash source=$sourceHash artifacts=$artifactHash"
