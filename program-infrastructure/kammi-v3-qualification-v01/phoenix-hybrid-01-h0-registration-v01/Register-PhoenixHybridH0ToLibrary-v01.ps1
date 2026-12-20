# Register PHOENIX-HYBRID-01 H0 as Proposed V3 research memory and bind
# individually addressable artifact references. This does not alter the H0 tree.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = 'C:\code land\clean-rust'
$ExperimentRoot = Join-Path $RepoRoot 'experiments\phoenix-hybrid-01'
$RegistrationRoot = $PSScriptRoot
$ManifestPath = Join-Path $RegistrationRoot 'PHOENIX-HYBRID-01-H0-ARTIFACT-MANIFEST-v01.json'
$ReceiptPath = Join-Path $RegistrationRoot 'PHOENIX-HYBRID-01-H0-LIBRARY-REGISTRATION-RECEIPT-v01.json'
$AttemptPath = Join-Path $RegistrationRoot ('ATTEMPT-' + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '.json')
$Endpoint = 'http://127.0.0.1:4193/mcp'
$ExpectedBranch = 'loopus-qwen35-08b-2026-10-02'
$ExpectedHead = '4daf48d04c9930255f2df05139f97343cc0c0f04'
$ExperimentKey = 'research:phoenix-hybrid-01-h0-assembly-flight'
$ManifestKey = 'research:phoenix-hybrid-01-h0-artifact-manifest-v01'
$Stage = 'preflight'
$Upserted = [System.Collections.Generic.List[object]]::new()
$Linked = [System.Collections.Generic.List[object]]::new()

function Get-Sha256Hex {
    param([Parameter(Mandatory)][byte[]]$Bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return -join ($sha.ComputeHash($Bytes) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function Invoke-V3Rpc {
    param([Parameter(Mandatory)][string]$Token, [Parameter(Mandatory)][int]$Id,
          [Parameter(Mandatory)][string]$Method, [Parameter(Mandatory)]$Params)
    $body = ConvertTo-Json -InputObject ([ordered]@{
        jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params
    }) -Depth 32 -Compress
    $response = Invoke-WebRequest -UseBasicParsing -Uri $Endpoint -Method Post `
        -ContentType 'application/json' -Headers @{
            Accept = 'application/json, text/event-stream'
            Authorization = "Bearer $Token"
        } -Body $body -TimeoutSec 15
    $json = $response.Content | ConvertFrom-Json -ErrorAction Stop
    if ($null -ne $json.PSObject.Properties['error'] -and $null -ne $json.error) {
        throw ("JSON-RPC {0}: {1}" -f $json.error.code, $json.error.message)
    }
    return $json.result
}

function Invoke-V3Tool {
    param([Parameter(Mandatory)][string]$Token, [Parameter(Mandatory)][ref]$RpcId,
          [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)]$Arguments,
          [switch]$AllowToolError)
    $id = $RpcId.Value
    $RpcId.Value = $id + 1
    $result = Invoke-V3Rpc -Token $Token -Id $id -Method 'tools/call' -Params @{
        name = $Name; arguments = $Arguments
    }
    if (-not $AllowToolError -and $result.isError) {
        $message = (@($result.content | ForEach-Object { $_.text }) -join '; ')
        throw ("V3 tool {0} failed: {1}" -f $Name, $message)
    }
    return $result
}

function Get-ExistingNode {
    param([Parameter(Mandatory)][string]$Token, [Parameter(Mandatory)][ref]$RpcId,
          [Parameter(Mandatory)][string]$Key)
    $result = Invoke-V3Tool -Token $Token -RpcId $RpcId -Name 'graph_get_node' `
        -Arguments @{ key = $Key } -AllowToolError
    if ($result.isError) {
        $message = (@($result.content | ForEach-Object { $_.text }) -join '; ')
        if ($message -like "node not found: $Key*") { return $null }
        throw ("Could not safely preflight {0}: {1}" -f $Key, $message)
    }
    return $result.structuredContent
}

try {
    if (-not (Test-Path -LiteralPath $ExperimentRoot -PathType Container)) {
        throw "H0 source directory not found: $ExperimentRoot"
    }
    if (Test-Path -LiteralPath $ReceiptPath -PathType Leaf) {
        throw "Registration receipt already exists; preserving it: $ReceiptPath"
    }
    $branch = (git -C $RepoRoot branch --show-current).Trim()
    $head = (git -C $RepoRoot rev-parse HEAD).Trim()
    if ($branch -cne $ExpectedBranch -or $head -cne $ExpectedHead) {
        throw 'Current workspace branch or HEAD differs from the reported H0 identity.'
    }
    $receiptSource = Join-Path $ExperimentRoot 'reports\CONSOLIDATED_RECEIPT.json'
    if (-not (Test-Path -LiteralPath $receiptSource -PathType Leaf)) {
        throw 'Consolidated H0 receipt is missing.'
    }
    $h0Receipt = Get-Content -Raw -LiteralPath $receiptSource | ConvertFrom-Json -ErrorAction Stop
    if ($h0Receipt.disposition -cne 'H0_DEVELOPMENT_ASSEMBLY_COMPLETE_NO_PROMOTION' -or
        $h0Receipt.production_readiness_claimed -or $h0Receipt.h1_confirmation_claimed -or
        $h0Receipt.diskann_completion_claimed) {
        throw 'H0 receipt disposition or non-promotion boundaries do not match the supplied scope.'
    }

    $sourceFiles = @(Get-ChildItem -LiteralPath $ExperimentRoot -File -Recurse | Sort-Object FullName)
    if ($sourceFiles.Count -ne 55) {
        throw ("Expected 55 existing H0 files; found {0}. Reconcile before registration." -f $sourceFiles.Count)
    }
    $fileRows = [System.Collections.Generic.List[object]]::new()
    foreach ($file in $sourceFiles) {
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Refusing reparse-point artifact: $($file.FullName)"
        }
        $full = [IO.Path]::GetFullPath($file.FullName)
        if (-not $full.StartsWith($ExperimentRoot + '\', [StringComparison]::OrdinalIgnoreCase)) {
            throw "Artifact path escaped H0 root: $full"
        }
        $relative = $full.Substring($ExperimentRoot.Length + 1).Replace('\', '/')
        $sha = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        $pathHash = Get-Sha256Hex -Bytes ([Text.Encoding]::UTF8.GetBytes($relative))
        $artifactId = 'phoenix-hybrid-01-h0-file-' + $pathHash.Substring(0, 16)
        $fileRows.Add([ordered]@{
            key = "research:$artifactId"
            relative_path = $relative
            source_uri = $full
            bytes = [long]$file.Length
            sha256 = $sha
            git_binding = 'workspace_file_not_present_in_HEAD_tree'
        })
    }

    $trackedPaths = @(git -C $RepoRoot ls-tree -r --name-only HEAD -- 'experiments/phoenix-hybrid-01')
    $sourceCommitBinding = if ($trackedPaths.Count -eq 0) {
        'UNVERIFIED: report branch/commit matches local HEAD, but no H0 files are present in that commit tree; files are workspace-only.'
    } else {
        'PARTIAL: some H0 paths occur in HEAD; per-file binding remains recorded in artifact manifest.'
    }
    $receiptHash = (Get-FileHash -LiteralPath $receiptSource -Algorithm SHA256).Hash.ToLowerInvariant()
    $totalBytes = 0L
    foreach ($row in $fileRows) { $totalBytes += [long]$row['bytes'] }
    $manifest = [ordered]@{
        schema = 'kammi.phoenix_hybrid_h0_artifact_manifest.v01'
        experiment_key = $ExperimentKey
        disposition = 'H0_DEVELOPMENT_ASSEMBLY_COMPLETE_NO_PROMOTION'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        reported_branch = $ExpectedBranch
        reported_audited_commit = $ExpectedHead
        local_head_branch = $branch
        local_head_commit = $head
        source_commit_binding = $sourceCommitBinding
        source_files_tracked_by_local_head = $trackedPaths.Count
        source_root = $ExperimentRoot
        file_count = $fileRows.Count
        total_bytes = $totalBytes
        digest_method = 'SHA-256 over each current regular workspace file; computed locally.'
        server_side_hash_verification = 'NOT_PERFORMED: V3 research_hash_artifact rejected this workspace path as outside configured allowlist roots.'
        artifact_bytes_copied = $false
        files = @($fileRows)
    }
    if (Test-Path -LiteralPath $ManifestPath -PathType Leaf) {
        $savedManifestJson = Get-Content -Raw -LiteralPath $ManifestPath
        $savedManifest = $savedManifestJson | ConvertFrom-Json -ErrorAction Stop
        if ($savedManifest.schema -cne 'kammi.phoenix_hybrid_h0_artifact_manifest.v01' -or
            $savedManifest.local_head_commit -cne $head -or
            $savedManifest.file_count -ne $fileRows.Count -or
            $savedManifest.total_bytes -ne $totalBytes -or
            @($savedManifest.files).Count -ne $fileRows.Count) {
            throw "Existing artifact manifest identity differs; preserving it: $ManifestPath"
        }
        $savedByPath = @{}
        foreach ($savedFile in $savedManifest.files) { $savedByPath[[string]$savedFile.relative_path] = $savedFile }
        foreach ($row in $fileRows) {
            $savedFile = $savedByPath[[string]$row['relative_path']]
            if ($null -eq $savedFile -or [long]$savedFile.bytes -ne [long]$row['bytes'] -or
                [string]$savedFile.sha256 -cne [string]$row['sha256'] -or
                [string]$savedFile.key -cne [string]$row['key']) {
                throw "Existing manifest does not match current source bytes; preserving it: $ManifestPath"
            }
        }
        $manifest = $savedManifest
        $manifestJson = $savedManifestJson
        $manifestHash = (Get-FileHash -LiteralPath $ManifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
    } else {
        $manifestJson = ConvertTo-Json -InputObject $manifest -Depth 20
        [IO.File]::WriteAllText($ManifestPath, $manifestJson, [Text.UTF8Encoding]::new($false))
        $manifestHash = (Get-FileHash -LiteralPath $ManifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    $manifestSourceHash = (Get-FileHash -LiteralPath $ManifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($manifestSourceHash -cne $manifestHash) { throw 'Manifest bytes changed during write.' }

    $artifactManifest = @($fileRows)
    $manifestNode = [ordered]@{
        key = $ManifestKey
        args = [ordered]@{
            namespace = 'research'; id = 'phoenix-hybrid-01-h0-artifact-manifest-v01'
            kind = 'artifact'; title = 'PHOENIX-HYBRID-01 H0 complete artifact hash manifest'
            summary = "Complete local SHA-256 and byte-length inventory for all 55 PHOENIX-HYBRID-01 H0 files. The list preserves source/output identities; bytes are already searchable in the Kammi Lab experiment index where DEV_OPEN and are not copied by this registration."
            authority_status = 'proposed'; evidence_sha256 = $manifestHash
            source_uri = $ManifestPath
            tags = @('phoenix-hybrid-01', 'h0', 'artifact-manifest', 'developmental', 'no-promotion')
            metadata = [ordered]@{
                schema = $manifest.schema; file_count = $manifest.file_count
                total_bytes = $manifest.total_bytes; source_commit_binding = $sourceCommitBinding
                server_side_hash_verification = $manifest.server_side_hash_verification
                files = $artifactManifest
            }
        }
    }

    $mainSummary = @'
Assembly Flight H0 is recorded as developmental assembly only. The authorized corpus contains 79 documents, 364 sections, and 507 spans. Three embedding configurations passed single/batch parity; exact nDCG@10 was 0.718 (gemma300_q4), 0.697 (jina_v5_nano_q4f16), and 0.607 (bge_small_q). tq4_rerank32 and PHXANN2 SphereCosine reported 1.000 retrieval fidelity on their stated tests; this does not complete DiskANN. Hybrid obligation discovery reached nDCG@10 0.819; hybrid ModernBERT NLI reached 0.820 at 3,987.8 ms p50. Geometric hybrid interior reached nDCG@10 0.730; Poincare and Lorentz H4 did not preserve semantic ordering. Release tests reported 3 passed; wild-bridge IPC reported 47 methods and 40 provenance traces. Blockers include absent mdbr-leaf-mt and offline vector-wgpu-kernel dependency bit-set v0.10.0. No production readiness, H1 confirmation, or DiskANN completion is claimed. H0 sources are locally hash inventoried, but the reported commit does not contain the current H0 files.
'@.Trim()

    $mainArgs = [ordered]@{
        namespace = 'research'; id = 'phoenix-hybrid-01-h0-assembly-flight'
        kind = 'experiment'; title = 'PHOENIX-HYBRID-01 Assembly Flight H0'
        summary = $mainSummary; authority_status = 'proposed'
        evidence_sha256 = $receiptHash; source_uri = [IO.Path]::GetFullPath($receiptSource)
        tags = @('phoenix-hybrid-01', 'h0', 'developmental', 'no-promotion', 'hybrid-retrieval')
        metadata = [ordered]@{
            disposition = 'H0_DEVELOPMENT_ASSEMBLY_COMPLETE_NO_PROMOTION'
            production_readiness_claimed = $false; h1_confirmation_claimed = $false
            diskann_completion_claimed = $false
            reported_branch = $ExpectedBranch; reported_audited_commit = $ExpectedHead
            local_head_branch = $branch; local_head_commit = $head
            source_commit_binding = $sourceCommitBinding
            artifact_manifest_key = $ManifestKey; artifact_manifest_sha256 = $manifestHash
            artifact_file_count = $fileRows.Count; artifact_total_bytes = $totalBytes
            h0_receipt = $h0Receipt
            boundaries = @(
                'Developmental H0 only; no production readiness or H1 confirmation.',
                'PHXANN2 DiskAnnReadiness reported vamana_built=false, pq_codes=false, asynchronous_beam_io=false; DiskANN is not complete.',
                'WILD01/WILD02 inferred edges remain non-authoritative.',
                'Consumed evaluation panels BEIR, WILD, Flight 01, WTNS, E012, FF, FAS, and JEV are not authorized for reuse by this registration.',
                'No experiment source file was modified by Library registration.'
            )
        }
    }

    $specs = [System.Collections.Generic.List[object]]::new()
    $specs.Add([pscustomobject]@{ key = $ExperimentKey; args = $mainArgs })
    $specs.Add([pscustomobject]@{ key = $ManifestKey; args = $manifestNode.args })
    foreach ($row in $fileRows) {
        $id = $row.key.Substring('research:'.Length)
        $specs.Add([pscustomobject]@{ key = $row.key; args = [ordered]@{
            namespace = 'research'; id = $id; kind = 'artifact'
            title = "PHOENIX-HYBRID-01 H0 artifact: $($row.relative_path)"
            summary = 'Individually addressable H0 workspace artifact reference. Current file bytes were SHA-256 hashed locally; V3 server-side hashing was denied for this source root. The Lab Library may expose the exact file through its existing artifact index when the file is DEV_OPEN.'
            authority_status = 'proposed'; evidence_sha256 = $row.sha256
            source_uri = $row.source_uri
            tags = @('phoenix-hybrid-01', 'h0', 'artifact', 'developmental', 'no-promotion')
            metadata = [ordered]@{
                relative_path = $row.relative_path; bytes = $row.bytes
                sha256_local = $row.sha256; source_commit_binding = $row.git_binding
                artifact_bytes_copied = $false
            }
        } })
    }

    $tokenPath = Join-Path $env:LOCALAPPDATA 'KammiV3\worker.token'
    if (-not (Test-Path -LiteralPath $tokenPath -PathType Leaf)) { throw 'User-scoped V3 Worker token is unavailable.' }
    $token = (Get-Content -Raw -LiteralPath $tokenPath).Trim()
    if ([string]::IsNullOrWhiteSpace($token)) { throw 'User-scoped V3 Worker token is empty.' }
    $health = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 5
    if ($health.status -cne 'ok' -or $health.server -cne 'kammi-v3') { throw 'V3 daemon health check failed.' }
    $rpcId = 1
    $list = Invoke-V3Rpc -Token $token -Id $rpcId -Method 'tools/list' -Params @{}
    $rpcId++
    $toolNames = @($list.tools | ForEach-Object { [string]$_.name })
    foreach ($required in @('graph_get_node', 'graph_upsert_node', 'graph_link', 'graph_checkpoint', 'graph_verify_consistency', 'graph_stats')) {
        if ($required -notin $toolNames) { throw "Worker capability missing: $required" }
    }

    $Stage = 'preflight-all-record-keys'
    foreach ($spec in $specs) {
        $existing = Get-ExistingNode -Token $token -RpcId ([ref]$rpcId) -Key $spec.key
        if ($null -ne $existing) {
            if ([string]$existing.evidence_sha256 -cne [string]$spec.args.evidence_sha256 -or
                [string]$existing.source_uri -cne [string]$spec.args.source_uri -or
                [string]$existing.authority_status -cne 'proposed') {
                throw "Existing V3 node conflicts with this proposed H0 packet; no overwrite attempted: $($spec.key)"
            }
        }
    }

    $Stage = 'upsert-proposed-records'
    foreach ($spec in $specs) {
        $existing = Get-ExistingNode -Token $token -RpcId ([ref]$rpcId) -Key $spec.key
        if ($null -ne $existing) {
            $Upserted.Add([ordered]@{ key = $spec.key; status = 'already_present_exact_evidence_binding' })
            continue
        }
        $result = Invoke-V3Tool -Token $token -RpcId ([ref]$rpcId) -Name 'graph_upsert_node' -Arguments $spec.args
        $sc = $result.structuredContent
        if ([string]$sc.authority_status -cne 'proposed') {
            throw "V3 returned an unexpected authority status for $($spec.key)."
        }
        $Upserted.Add([ordered]@{ key = $spec.key; status = 'created'; content_sha256 = [string]$sc.content_sha256 })
    }

    $Stage = 'link-artifacts-to-experiment'
    foreach ($spec in $specs | Where-Object { $_.key -cne $ExperimentKey }) {
        $existing = Invoke-V3Tool -Token $token -RpcId ([ref]$rpcId) -Name 'graph_traverse' `
            -Arguments @{ start_key = $spec.key; max_depth = 1; edge_kinds = @('part_of') } -AllowToolError
        $hasLink = $false
        if (-not $existing.isError) {
            foreach ($hit in @($existing.structuredContent.hits)) {
                if ($null -ne $hit.node -and [string]$hit.node.key -ceq $ExperimentKey) { $hasLink = $true }
            }
        }
        if ($hasLink) {
            $Linked.Add([ordered]@{ source_key = $spec.key; target_key = $ExperimentKey; status = 'already_present' })
            continue
        }
        $null = Invoke-V3Tool -Token $token -RpcId ([ref]$rpcId) -Name 'graph_link' -Arguments @{
            source_key = $spec.key; target_key = $ExperimentKey; kind = 'part_of'; weight = 1.0
            rationale = 'This hash-bound source/output artifact belongs to the PHOENIX-HYBRID-01 Assembly Flight H0 evidence lineage; registration preserves its H0 developmental and non-promotion boundary.'
        }
        $Linked.Add([ordered]@{ source_key = $spec.key; target_key = $ExperimentKey; status = 'created' })
    }

    $Stage = 'checkpoint-and-verify'
    $null = Invoke-V3Tool -Token $token -RpcId ([ref]$rpcId) -Name 'graph_checkpoint' -Arguments @{}
    $consistency = Invoke-V3Tool -Token $token -RpcId ([ref]$rpcId) -Name 'graph_verify_consistency' -Arguments @{}
    $stats = Invoke-V3Tool -Token $token -RpcId ([ref]$rpcId) -Name 'graph_stats' -Arguments @{}
    if (-not $consistency.structuredContent.consistent) { throw 'V3 graph consistency verification did not pass.' }

    $Stage = 'write-local-receipt'
    $scriptHash = (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $finalReceipt = [ordered]@{
        schema = 'kammi.phoenix_hybrid_h0_library_registration_receipt.v01'
        status = 'PHOENIX_HYBRID_01_H0_REGISTERED_PROPOSED'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        endpoint = $Endpoint; experiment_key = $ExperimentKey; manifest_key = $ManifestKey
        authority_status = 'proposed'; h0_disposition = $h0Receipt.disposition
        reported_branch = $ExpectedBranch; reported_commit = $ExpectedHead
        local_head_branch = $branch; local_head_commit = $head
        source_commit_binding = $sourceCommitBinding; tracked_h0_paths = $trackedPaths.Count
        source_file_count = $fileRows.Count; source_total_bytes = $totalBytes
        artifact_nodes_total = $specs.Count - 1; records_total = $specs.Count
        links = $Linked.Count; manifest_sha256 = $manifestHash
        primary_receipt_sha256 = $receiptHash; registration_script_sha256 = $scriptHash
        server_side_source_hashing = 'DENIED_OUTSIDE_CONFIGURED_ALLOWLIST; local hashes are recorded as local verification.'
        artifact_bytes_copied = $false; experiment_tree_modified = $false
        upserted_nodes = @($Upserted); lineage_links = @($Linked)
        v3_stats_after = $stats.structuredContent; consistency_after = $consistency.structuredContent
    }
    $receiptJson = ConvertTo-Json -InputObject $finalReceipt -Depth 24
    [IO.File]::WriteAllText($ReceiptPath, $receiptJson, [Text.UTF8Encoding]::new($false))
    [pscustomobject]@{
        status = $finalReceipt.status; experiment_key = $ExperimentKey
        authority_status = 'proposed'; source_file_count = $fileRows.Count
        artifact_nodes = $specs.Count - 1; total_nodes = $specs.Count; lineage_links = $Linked.Count
        source_commit_binding = $sourceCommitBinding; manifest_sha256 = $manifestHash
        receipt_path = $ReceiptPath; receipt_sha256 = (Get-FileHash -LiteralPath $ReceiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
        v3_revision = $stats.structuredContent.revision; graph_consistent = [bool]$consistency.structuredContent.consistent
    } | ConvertTo-Json -Depth 8 -Compress
}
catch {
    $failure = [ordered]@{
        schema = 'kammi.phoenix_hybrid_h0_registration_attempt.v01'
        status = 'FAILED_OR_PARTIAL_ATTEMPT_PRESERVED'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        stage = $Stage; experiment_key = $ExperimentKey
        created_or_matched_nodes = @($Upserted); created_or_matched_links = @($Linked)
        error = $_.Exception.Message
        source_tree_modified = $false
    }
    $failureJson = ConvertTo-Json -InputObject $failure -Depth 12
    [IO.File]::WriteAllText($AttemptPath, $failureJson, [Text.UTF8Encoding]::new($false))
    throw
}
finally {
    $token = $null
    Remove-Variable token -ErrorAction SilentlyContinue
}
