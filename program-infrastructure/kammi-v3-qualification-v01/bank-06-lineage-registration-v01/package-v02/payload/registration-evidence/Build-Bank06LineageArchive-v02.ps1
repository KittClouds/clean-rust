#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$sourceRoot = 'C:\code land\clean-rust\experiments\bonsai-05-osg\experiments\bank-06-dsa-01'
$packageRoot = Join-Path $PSScriptRoot 'package-v02'
$payloadRoot = Join-Path $packageRoot 'payload'
$preservationRoot = 'D:\kammi-preservation\bank06-dsa01-lineage-v02-20261126'
$archiveName = 'BANK-06-DSA01-FULL-LINEAGE-v02.zip'
$manifestName = 'BANK-06-DSA01-ARCHIVE-MANIFEST-v02.json'
$scopeName = 'BANK-06-DSA01-LINEAGE-SCOPE-AND-LOG-COVERAGE-v02.json'
$receiptName = 'BANK-06-DSA01-ARCHIVE-BUILD-RECEIPT-v02.json'

if (-not (Test-Path -LiteralPath $sourceRoot -PathType Container)) { throw 'BANK_SOURCE_ROOT_MISSING' }
if (Test-Path -LiteralPath $packageRoot) { throw 'PACKAGE_ROOT_ALREADY_EXISTS_PRESERVE_AND_VERSION' }
if (Test-Path -LiteralPath $preservationRoot) { throw 'PRESERVATION_ROOT_ALREADY_EXISTS_PRESERVE_AND_VERSION' }

$bankFiles = @(Get-ChildItem -LiteralPath $sourceRoot -Recurse -File -Force | Where-Object {
    $_.FullName -notmatch '\\target\\|\\__pycache__\\' -and $_.Extension -ne '.pyc'
})
$bankDirs = @(Get-ChildItem -LiteralPath $sourceRoot -Recurse -Directory -Force | Where-Object {
    $_.FullName -notmatch '\\target\\|\\__pycache__\\'
})
if (@($bankFiles | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count -gt 0 -or
    @($bankDirs | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count -gt 0) {
    throw 'BANK_SOURCE_REPARSE_POINT_FOUND'
}

$extraFiles = @(
    @{ Source='C:\code land\clean-rust\experiments\bonsai-05-osg\experiments\osg-03-g9\OSG-03-G9-CLOSEOUT-MANIFEST.json'; Destination='lineage-parents\osg-03-g9\OSG-03-G9-CLOSEOUT-MANIFEST.json'; Role='CRYPTOGRAPHIC_PARENT'; Expected='f275492d5951f8dc6be5e55db8e82eee4457949378751a74d2c2b4ee3355c6ca' },
    @{ Source='C:\code land\clean-rust\experiments\bonsai-05-osg\experiments\osg-03-g9\OSG-03-G9-HANDOFF-RECEIPT.json'; Destination='lineage-parents\osg-03-g9\OSG-03-G9-HANDOFF-RECEIPT.json'; Role='CRYPTOGRAPHIC_PARENT'; Expected='2767eb567a1c4a377c0e1cf2e5e9c1b41fec2db13594a312c7d963ec829a50d0' },
    @{ Source='C:\code land\clean-rust\experiments\bonsai-05-osg\experiments\osg-03-g9\OSG-03-G9-CAPABILITY-AND-BBT-REGISTRY.json'; Destination='lineage-parents\osg-03-g9\OSG-03-G9-CAPABILITY-AND-BBT-REGISTRY.json'; Role='CRYPTOGRAPHIC_PARENT'; Expected='8247ae5a93f1846e5f4e53501c601bc1da66c9b4ea2ff9ed4ae3bef480bd3b67' },
    @{ Source='C:\code land\clean-rust\experiments\bonsai-05-osg\experiments\bank-design-draft\BANK-PRELIMINARY-DESIGN-AND-INDEXING-MEMO.md'; Destination='lineage-parents\bank-design-draft\BANK-PRELIMINARY-DESIGN-AND-INDEXING-MEMO.md'; Role='CRYPTOGRAPHIC_PARENT'; Expected='1e7873fbeedb34e13b35bb499e93390351117415e1c08f18add2224fed07454e' },
    @{ Source='C:\code land\clean-rust\experiments\bonsai-05-osg\OSG-00-ANCESTRY-AND-DELTA.md'; Destination='contextual-history\OSG-00-ANCESTRY-AND-DELTA.md'; Role='CONTEXTUAL_HISTORY_NOT_PARENT_EDGE'; Expected=$null },
    @{ Source='C:\code land\clean-rust\experiments\ff-s15-bank-04\REPORT.md'; Destination='contextual-history\FF-S15-BANK-04\REPORT.md'; Role='CONTEXTUAL_HISTORY_NOT_PARENT_EDGE'; Expected=$null },
    @{ Source='C:\code land\clean-rust\experiments\ff-s15-bank-05\REPORT.md'; Destination='contextual-history\FF-S15-BANK-05\REPORT.md'; Role='CONTEXTUAL_HISTORY_NOT_PARENT_EDGE'; Expected=$null },
    @{ Source='C:\Users\shuga\.codex\attachments\4c603ffe-983b-4559-9358-6b1d334afa8b\Pasted text.txt'; Destination='incoming-handoff\BANK-06-closeout-handoff.txt'; Role='USER_SUPPLIED_HANDOFF'; Expected=$null },
    @{ Source=(Join-Path $PSScriptRoot 'V3-GRAPH-WRITE-ROLE-PROBE-v01.json'); Destination='registration-evidence\V3-GRAPH-WRITE-ROLE-PROBE-v01.json'; Role='READ_ONLY_ROLE_PROBE'; Expected='9c12e7f0a7c1489d4a5166d343b78b26887aa4cd57c19b801b73e54690711835' },
    @{ Source=(Join-Path $PSScriptRoot 'BUILD-ATTEMPT-RECEIPT-v01.json'); Destination='registration-evidence\BUILD-ATTEMPT-RECEIPT-v01.json'; Role='INCOMPLETE_FAILURE_RECEIPT_OUTPUT'; Expected='abdfbffecbe18ed94df9829819e596ee285b52a94aa108514452a9121721c789' },
    @{ Source=(Join-Path $PSScriptRoot 'BUILD-ATTEMPT-RECEIPT-v02.json'); Destination='registration-evidence\BUILD-ATTEMPT-RECEIPT-v02.json'; Role='PACKAGING_FAILURE_LOG'; Expected='742a6982bef54ea02b1691cd9fc4059008535089a864f7e86a0fa6bd18185a2a' },
    @{ Source=(Join-Path $PSScriptRoot 'Build-Bank06LineageArchive-v01.ps1'); Destination='registration-evidence\Build-Bank06LineageArchive-v01.ps1'; Role='FAILED_ARCHIVE_BUILDER_SOURCE'; Expected=$null },
    @{ Source=(Join-Path $PSScriptRoot 'Build-Bank06LineageArchive-v02.ps1'); Destination='registration-evidence\Build-Bank06LineageArchive-v02.ps1'; Role='ARCHIVE_BUILDER_SOURCE'; Expected=$null },
    @{ Source='C:\code land\clean-rust\experiments\bonsai-05-osg\experiments\bank-06-dsa-01\eng-idx-01\target\release\eng_idx_bench.exe'; Destination='observed-unsealed-build-output\eng-idx-01\eng_idx_bench.exe'; Role='OBSERVED_UNSEALED_BUILD_OUTPUT'; Expected=$null },
    @{ Source='C:\code land\clean-rust\experiments\bonsai-05-osg\experiments\bank-06-dsa-01\eng-idx-01\target\release\eng_idx_bench.pdb'; Destination='observed-unsealed-build-output\eng-idx-01\eng_idx_bench.pdb'; Role='OBSERVED_UNSEALED_BUILD_OUTPUT'; Expected=$null },
    @{ Source='C:\code land\clean-rust\program-infrastructure\kammi-v3-qualification-v01\receipts\live-library-final-record-receipt-v01.json'; Destination='library-parent\live-library-final-record-receipt-v01.json'; Role='CUSTODY_PARENT_RECEIPT'; Expected=$null }
)

foreach ($x in $extraFiles) {
    if (-not (Test-Path -LiteralPath $x.Source -PathType Leaf)) { throw "REQUIRED_LINEAGE_FILE_MISSING:$($x.Source)" }
    $item = Get-Item -LiteralPath $x.Source -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "LINEAGE_FILE_REPARSE_POINT:$($x.Source)" }
    if ($x.Expected) {
        $actual = (Get-FileHash -LiteralPath $x.Source -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -cne $x.Expected) { throw "BOUND_PARENT_HASH_MISMATCH:$($x.Source)" }
    }
}

New-Item -ItemType Directory -Path $payloadRoot -Force | Out-Null
$entries = [System.Collections.Generic.List[object]]::new()

function Copy-VerifiedFile([string]$source, [string]$destinationRelative, [string]$role, [string]$sourceRelative) {
    $destination = Join-Path $payloadRoot $destinationRelative
    $parent = Split-Path -Parent $destination
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    if (Test-Path -LiteralPath $destination) { throw "DESTINATION_ALREADY_EXISTS:$destination" }
    $sourceInfo = Get-Item -LiteralPath $source -Force
    $sourceHash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::Copy($source, $destination, $false)
    $destinationInfo = Get-Item -LiteralPath $destination -Force
    $destinationHash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($sourceInfo.Length -ne $destinationInfo.Length -or $sourceHash -cne $destinationHash) { throw "COPY_INTEGRITY_MISMATCH:$source" }
    $entries.Add([ordered]@{
        path = ($destinationRelative -replace '\\','/')
        role = $role
        source_path = $source
        source_relative_path = $sourceRelative
        bytes = [long]$sourceInfo.Length
        sha256 = $sourceHash
        copy_verified = $true
    })
}

foreach ($file in ($bankFiles | Sort-Object FullName)) {
    $relative = $file.FullName.Substring($sourceRoot.Length).TrimStart('\')
    Copy-VerifiedFile $file.FullName (Join-Path 'bank-06-dsa-01' $relative) 'BANK_06_COMPLETE_LOCAL_ARTIFACT_TREE' $relative
}
foreach ($x in $extraFiles) {
    $relative = $null
    if ($x.Source.StartsWith($sourceRoot, [StringComparison]::OrdinalIgnoreCase)) { $relative = $x.Source.Substring($sourceRoot.Length).TrimStart('\') }
    Copy-VerifiedFile $x.Source $x.Destination $x.Role $relative
}

$scope = [ordered]@{
    schema = 'kammi.bank06.lineage_archive_scope.v01'
    receipt_id = 'BANK06_DSA01_LINEAGE_ARCHIVE_SCOPE_V02'
    created_utc = [DateTime]::UtcNow.ToString('o')
    experiment = 'BANK-06 / BONSAI-BANK-06 / DSA-01'
    separate_engineering_study = 'ENG-IDX-01'
    included_scope = [ordered]@{
        bank_06_tree = 'All regular files in the local BANK-06 DSA-01 directory, including preparation, v1.1/v1.2/v1.3 successors, structured results, terminal closeout, all eight retired split files, negative-data records, and ENG-IDX-01 source/evidence; target build intermediates, __pycache__, and .pyc excluded.'
        bound_parents = 'The four exact parents listed in 00-ANCESTRY-AND-IDENTITY-RESOLUTION.md are copied and hash checked.'
        contextual_history = 'OSG-00 ancestry delta and FF-S15-BANK-04/05 reports are included as contextual history only, not cryptographic parent edges.'
        build_outputs = 'eng_idx_bench.exe and .pdb are included as observed local build outputs; they are not listed as a sealed release in ENG-IDX-01 closeout.'
        custody = 'The local live-library parent custody receipt is included to bind the new append-only successor seal.'
    }
    log_coverage = [ordered]@{
        raw_log_files_found_in_bank_tree = 0
        stdout_stderr_files_found_in_bank_tree = 0
        bank_named_codex_run_directory_found = $false
        structured_results_and_receipts_included = $true
        supplied_handoff_included = $true
        unavailable = @('Raw console stdout/stderr and standalone .log files were not found in the Bank-06 tree or a Bank-named D:\codex-runs directory.', 'The supplied handoff references output.txt, but no output.txt was found in the Bank-06 tree; that raw output is unavailable.')
    }
    exclusions = @(
        'No raw OSG-03-G9 adjudication, blinded, or held-out packets; only the four exact parent records bound by BANK-06 are included.',
        'No prior FF-S15-BANK split rows or task data; FF-S15-BANK-04/05 reports are included only as contextual history.',
        'No target build intermediates, Python bytecode, caches, credentials, or live service state.',
        'No experiment rerun, rescoring, retraining, or benchmark modification.'
    )
    authority_note = 'The BANK-06 closeout records an OWNER_GO reference, but a separate owner-go receipt was not located; the reference is preserved as asserted by the closeout, not independently verified here.'
    v3_graph_status = 'BLOCKED_READER_ROLE_ONLY; no V3 graph mutation was performed.'
    bank_06_recorded_scientific_disposition = @('BANK_06_V1_3_EXECUTABLE_9_OF_9_PASS_PRESERVED','BANK_06_SPECIFICATION_COVERAGE_PARTIAL','BANK_06_TRACEABILITY_ADDENDUM_ACCEPTED','BANK_06_V1_3_PERMANENTLY_FROZEN','READY_FOR_LIBRARY_REGISTRATION_ONLY')
    bank_06_negative_data_count = 5
    bank_06_terminal_split_files = 8
    source_file_count = $bankFiles.Count
    copied_source_file_count = $bankFiles.Count
}
$scopePath = Join-Path $payloadRoot 'BANK-06-DSA01-LINEAGE-SCOPE-AND-LOG-COVERAGE-v01.json'
[IO.File]::WriteAllText($scopePath, (($scope | ConvertTo-Json -Depth 10) + [Environment]::NewLine), [Text.UTF8Encoding]::new($false))
$scopeHash = (Get-FileHash -LiteralPath $scopePath -Algorithm SHA256).Hash.ToLowerInvariant()
$scopeBytes = (Get-Item -LiteralPath $scopePath).Length
$entries.Add([ordered]@{ path='BANK-06-DSA01-LINEAGE-SCOPE-AND-LOG-COVERAGE-v01.json'; role='ARCHIVE_SCOPE_AND_LOG_COVERAGE_RECEIPT'; source_path=$null; source_relative_path=$null; bytes=[long]$scopeBytes; sha256=$scopeHash; copy_verified=$true })

$payloadByteTotal = 0L
foreach ($entry in $entries) { $payloadByteTotal += [long]$entry['bytes'] }
$manifest = [ordered]@{
    schema = 'kammi.bank06.lineage_archive_manifest.v01'
    manifest_id = 'BANK06_DSA01_FULL_LINEAGE_ARCHIVE_MANIFEST_V02'
    created_utc = [DateTime]::UtcNow.ToString('o')
    experiment = 'BANK-06 / BONSAI-BANK-06 / DSA-01'
    separate_engineering_study = 'ENG-IDX-01'
    source_root = $sourceRoot
    payload_file_count = $entries.Count
    payload_total_bytes = $payloadByteTotal
    manifest_embedded_path = $manifestName
    manifest_self_hash_note = 'This manifest enumerates every payload file except itself to avoid recursive self-hashing; its SHA-256 and byte length are bound by the external registration request.'
    files = @($entries | Sort-Object { $_['path'] })
}
$manifestPath = Join-Path $payloadRoot $manifestName
[IO.File]::WriteAllText($manifestPath, (($manifest | ConvertTo-Json -Depth 12) + [Environment]::NewLine), [Text.UTF8Encoding]::new($false))
$manifestHash = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
$manifestBytes = (Get-Item -LiteralPath $manifestPath).Length

New-Item -ItemType Directory -Path $packageRoot -Force | Out-Null
$archivePath = Join-Path $packageRoot $archiveName
if (Test-Path -LiteralPath $archivePath) { throw 'ARCHIVE_DESTINATION_ALREADY_EXISTS' }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($payloadRoot, $archivePath, [IO.Compression.CompressionLevel]::Optimal, $false)
$archiveInfo = Get-Item -LiteralPath $archivePath
$archiveHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()

$zip = [IO.Compression.ZipFile]::OpenRead($archivePath)
try {
    $zipEntries = @($zip.Entries | Where-Object { -not [string]::IsNullOrEmpty($_.Name) })
    if ($zipEntries.Count -ne ($entries.Count + 1)) { throw 'ARCHIVE_ENTRY_COUNT_MISMATCH' }
    foreach ($e in $entries) {
        $zipEntry = $zipEntries | Where-Object FullName -eq $e['path'] | Select-Object -First 1
        if ($null -eq $zipEntry -or [long]$zipEntry.Length -ne [long]$e['bytes']) { throw "ARCHIVE_ENTRY_MISSING_OR_SIZE_MISMATCH:$($e['path'])" }
        $stream = $zipEntry.Open()
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $entryHash = ([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-','').ToLowerInvariant() }
        finally { $stream.Dispose(); $sha.Dispose() }
        if ($entryHash -cne $e['sha256']) { throw "ARCHIVE_ENTRY_HASH_MISMATCH:$($e['path'])" }
    }
    $embeddedManifest = $zipEntries | Where-Object FullName -eq $manifestName | Select-Object -First 1
    if ($null -eq $embeddedManifest -or [long]$embeddedManifest.Length -ne $manifestBytes) { throw 'EMBEDDED_MANIFEST_MISSING' }
    $stream = $embeddedManifest.Open()
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $embeddedHash = ([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-','').ToLowerInvariant() }
    finally { $stream.Dispose(); $sha.Dispose() }
    if ($embeddedHash -cne $manifestHash) { throw 'EMBEDDED_MANIFEST_HASH_MISMATCH' }
} finally { $zip.Dispose() }

$receipt = [ordered]@{
    schema = 'kammi.bank06.lineage_archive_build_receipt.v01'
    receipt_id = 'BANK06_DSA01_LINEAGE_ARCHIVE_BUILD_RECEIPT_V02'
    created_utc = [DateTime]::UtcNow.ToString('o')
    status = 'BANK06_LINEAGE_ARCHIVE_BUILT_AND_VERIFIED'
    archive_path = $archivePath
    archive_bytes = [long]$archiveInfo.Length
    archive_sha256 = $archiveHash
    manifest_path = $manifestPath
    manifest_bytes = [long]$manifestBytes
    manifest_sha256 = $manifestHash
    payload_file_count_excluding_manifest = $entries.Count
    zip_entry_count_including_manifest = $zipEntries.Count
    source_bank_file_count = $bankFiles.Count
    source_bank_bytes = [long](($bankFiles | Measure-Object Length -Sum).Sum)
    all_payload_hashes_reverified_from_zip = $true
    raw_log_files_found = 0
    v3_graph_write_performed = $false
    v3_graph_blocker = 'Current V3 token resolves to Reader role; graph_upsert_node was denied with -32003. No graph mutation attempted.'
}
$receiptPath = Join-Path $packageRoot $receiptName
[IO.File]::WriteAllText($receiptPath, (($receipt | ConvertTo-Json -Depth 8) + [Environment]::NewLine), [Text.UTF8Encoding]::new($false))

New-Item -ItemType Directory -Path $preservationRoot -Force | Out-Null
foreach ($name in @($archiveName,$manifestName,$scopeName,$receiptName)) {
    $source = if ($name -eq $manifestName) { $manifestPath } elseif ($name -eq $scopeName) { $scopePath } else { Join-Path $packageRoot $name }
    if ($name -eq $archiveName -or $name -eq $receiptName) { $source = Join-Path $packageRoot $name }
    $dest = Join-Path $preservationRoot $name
    if (Test-Path -LiteralPath $dest) { throw "PRESERVATION_DESTINATION_ALREADY_EXISTS:$dest" }
    [IO.File]::Copy($source, $dest, $false)
    if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant() -cne (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToLowerInvariant()) { throw "PRESERVATION_COPY_HASH_MISMATCH:$name" }
}

$receipt | ConvertTo-Json -Depth 8
