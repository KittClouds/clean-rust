#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repo = 'C:\code land\clean-rust'
$revc = Join-Path $repo 'experiments\phoenix-contextual-retrieval-03\rev_c'
$integration = Join-Path $repo 'experiments\phoenix-qps-revc-integration'
$out = Join-Path $integration 'custody\owner-closeout-v01'
$receiptPath = Join-Path $out 'RECEIPT-HASH-RECONCILIATION.json'
$reportPath = Join-Path $out 'OWNER-CLOSEOUT.md'
$manifestPath = Join-Path $revc 'IT3_REVC_CANDIDATE_MANIFEST.json'
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json

if (Test-Path -LiteralPath $receiptPath) { throw 'RECONCILIATION_RECEIPT_ALREADY_EXISTS' }
if (Test-Path -LiteralPath $reportPath) { throw 'CLOSEOUT_REPORT_ALREADY_EXISTS' }
if ($manifest.candidate_id -cne 'It3_RevC_FastLazy_StrictRevC_T4IdfCov085') { throw 'FROZEN_CANDIDATE_ID_MISMATCH' }

$sourcePaths = [ordered]@{
    revc_cargo_toml = Join-Path $revc 'Cargo.toml'
    revc_lib_rs = Join-Path $revc 'src\lib.rs'
    revc_safety_rs = Join-Path $revc 'src\rev_c_safety.rs'
    revc_ablation_rs = Join-Path $revc 'src\bin\it3_revc_ablation.rs'
    revc_ablation_json = Join-Path $revc 'results\it3_revc_dev_ablation.json'
    frozen_t8_manifest_json = Join-Path $repo 'experiments\phoenix-contextual-retrieval-03\IT3_CANDIDATE_MANIFEST.json'
    frozen_t8_lib_rs = Join-Path $repo 'experiments\phoenix-contextual-retrieval-03\qps_it3_eval\src\lib.rs'
    frozen_it2_revb_manifest_json = Join-Path $repo 'experiments\phoenix-contextual-retrieval-02\FROZEN_CANDIDATE_REVB_MANIFEST.json'
    sealed_48case_it3_safety_suite_jsonl = Join-Path $repo 'experiments\phoenix-contextual-retrieval-03\phoenix_it3_safety_suite.jsonl'
}

function Get-ArtifactRecord([string]$Path, [string]$ExpectedSha256 = '') {
    $item = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($item.PSIsContainer) { throw "EXPECTED_FILE:$Path" }
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
    $matches = [string]::IsNullOrEmpty($ExpectedSha256) -or $actual -ceq $ExpectedSha256.ToLowerInvariant()
    return [ordered]@{
        path = $Path.Substring($repo.Length + 1).Replace('\', '/')
        bytes = [long]$item.Length
        expected_sha256 = if ([string]::IsNullOrEmpty($ExpectedSha256)) { $null } else { 'sha256:' + $ExpectedSha256.ToLowerInvariant() }
        actual_sha256 = 'sha256:' + $actual
        match = $matches
    }
}

$sourceRecords = @()
foreach ($key in $sourcePaths.Keys) {
    $expected = [string]$manifest.sha256_hashes.$key
    $sourceRecords += Get-ArtifactRecord -Path $sourcePaths[$key] -ExpectedSha256 $expected
}

$candidateManifestRecord = Get-ArtifactRecord -Path $manifestPath
$receiptRecords = @()
foreach ($stem in @('HELDOUT_EXECUTION_RECEIPT', 'HELDOUT_PREREGISTRATION')) {
    $jsonPath = Join-Path $revc ($stem + '.json')
    $sidecarPath = Join-Path $revc ($stem + '.sha256')
    $sidecar = (Get-Content -LiteralPath $sidecarPath -Raw).Trim()
    if ($sidecar -notmatch ('^(?<sha>[0-9a-fA-F]{64})\s+' + [regex]::Escape($stem + '.json') + '$')) {
        throw "SIDECAR_FORMAT_MISMATCH:$stem"
    }
    $declared = $Matches.sha.ToLowerInvariant()
    $record = Get-ArtifactRecord -Path $jsonPath -ExpectedSha256 $declared
    $record['sidecar_path'] = $sidecarPath.Substring($repo.Length + 1).Replace('\', '/')
    $record['sidecar_sha256'] = 'sha256:' + (Get-FileHash -LiteralPath $sidecarPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $receiptRecords += $record
}

$feasibilityPath = Join-Path $integration 'INTEGRATION_FEASIBILITY_AND_CONTRACT.md'
$feasibilityText = Get-Content -LiteralPath $feasibilityPath -Raw
$heldoutReceiptSha = [string]$receiptRecords[0].actual_sha256
if (-not $feasibilityText.Contains($heldoutReceiptSha.Substring(7))) { throw 'DOCUMENTED_HELDOUT_RECEIPT_HASH_MISMATCH' }

$resultRecords = @()
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $integration 'results') -File | Sort-Object Name) {
    $resultRecords += Get-ArtifactRecord -Path $file.FullName
}
$documentRecords = @()
foreach ($name in @(
    'GATE_A_AND_B_COMPLETION_AMENDMENT_REPORT.md',
    'GATE_A_AND_B_EXIT_DOSSIER.md',
    'INTEGRATION_FEASIBILITY_AND_CONTRACT.md',
    'SOURCE_GRANULARITY_QUALIFICATION_REPORT.md',
    'PRE_CANARY_GATE_RECEIPT_v1_4.md'
)) {
    $documentRecords += Get-ArtifactRecord -Path (Join-Path $integration $name)
}

$allRecords = @($candidateManifestRecord) + $sourceRecords + $receiptRecords + $resultRecords + $documentRecords
$mismatches = @($allRecords | Where-Object { -not $_.match })
if ($mismatches.Count) { throw ('HASH_RECONCILIATION_MISMATCH:' + ($mismatches.path -join ',')) }

$record = [ordered]@{
    schema = 'phoenix.qps.revc.owner-closeout-hash-reconciliation/v01'
    status = 'RECEIPT_HASH_RECONCILIATION_PASS'
    candidate_id = [string]$manifest.candidate_id
    candidate_manifest = $candidateManifestRecord
    frozen_candidate_sources = $sourceRecords
    heldout_receipts = $receiptRecords
    integration_result_files = $resultRecords
    integration_documents = $documentRecords
    counts = [ordered]@{
        candidate_manifest = 1
        manifest_bound_source_files = $sourceRecords.Count
        heldout_receipt_sidecars = $receiptRecords.Count
        integration_result_files = $resultRecords.Count
        integration_documents = $documentRecords.Count
        total_artifact_hashes_reconciled = $allRecords.Count
    }
    owner_disposition = [ordered]@{
        beir_question_a = 'CONFIRMED'
        phoenix_native_integration = 'MERGED_DEFAULT_OFF'
        shadow_engineering = 'QUALIFIED'
        phoenix_top10_transfer = 'NOT_ESTABLISHED'
        gate_c = 'NO_GO'
        production_default = 'DisabledIncumbentL0'
        revc_frozen_candidate = 'PRESERVED'
        further_revc_tuning = 'NOT_AUTHORIZED'
    }
    integrity_boundary = [ordered]@{
        candidate_or_receipt_sources_modified = $false
        heldout_receipt_body_parsed = $false
        heldout_queries_or_qrels_opened = $false
        blinded_judgments_or_sealed_keys_opened = $false
        metrics_recomputed = $false
        scientific_disposition_reopened = $false
    }
    reconciliation_utc = [DateTime]::UtcNow.ToString('o')
}

$json = ($record | ConvertTo-Json -Depth 12) + [Environment]::NewLine
$file = [IO.File]::Open($receiptPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
try { $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json); $file.Write($bytes, 0, $bytes.Length); $file.Flush($true) } finally { $file.Dispose() }

$lines = @(
    '# Phoenix QPS RevC Owner Closeout',
    '',
    '**Status:** `RECEIPT_HASH_RECONCILIATION_PASS`  ',
    '**Candidate:** `It3_RevC_FastLazy_StrictRevC_T4IdfCov085`  ',
    '**Manifest SHA-256:** `' + $candidateManifestRecord.actual_sha256 + '`',
    '',
    '## Owner disposition retained',
    '',
    '- BEIR Question A: confirmed.',
    '- Phoenix native integration: merged, default off.',
    '- Shadow engineering: qualified.',
    '- Phoenix top-10 transfer: not established.',
    '- Gate C: no-go.',
    '- Production default: `DisabledIncumbentL0`.',
    '- ReVC candidate: preserved. Further ReVC tuning is not authorized.',
    '',
    '## Hash reconciliation',
    '',
    'Reconciled the frozen candidate manifest and all nine manifest-bound files, both held-out receipt sidecars and their JSON identities, every result file in the ReVC integration results directory, and the five supporting integration reports. See `RECEIPT-HASH-RECONCILIATION.json` for byte counts and full SHA-256 values.',
    '',
    'The held-out receipt body, held-out query/qrel content, blinded judgments, and sealed key were not parsed or displayed. This closeout does not recompute metrics or reopen the Gate C scientific disposition.',
    '',
    '## Custody and follow-on',
    '',
    'This closeout adds only reconciliation metadata and the owner disposition. It does not edit the frozen candidate, Phoenix native implementation, production default, evaluation materials, or experiment results. Any Library registration must seal this closeout as a new append-only record; it must not replace earlier seals.'
)
$report = ($lines -join [Environment]::NewLine) + [Environment]::NewLine
[IO.File]::WriteAllText($reportPath, $report, [Text.UTF8Encoding]::new($false))

Write-Output "STATUS=$($record.status)"
Write-Output "HASHES=$($record.counts.total_artifact_hashes_reconciled)"
Write-Output "RECEIPT=$receiptPath"
Write-Output "REPORT=$reportPath"
