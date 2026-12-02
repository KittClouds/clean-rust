Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Repo = 'C:\code land\clean-rust'
$Exp = Join-Path $Repo 'experiments\genesis-gen-04'
$Package = Join-Path $Exp 'descriptive-v02-ai-track2'
$Stage = 'D:\kammi-v3-evidence-allowlist\genesis-gen-04-track2-ai-dev-v02'
$ReceiptPath = Join-Path $Exp 'GENESIS_TRACK_II_AI_V3_LIBRARY_INGEST_RECEIPT_V02.json'
$Endpoint = 'http://127.0.0.1:4193/mcp'
$GatewayReindex = 'http://127.0.0.1:4196/admin/library/reindex'
$Actor = 'Phae (Codex /root local agent)'
$ExperimentKey = 'research:genesis-gen04-track2-ai-development-candidate-v01'
$ParentKey = 'research:genesis-gen04-descriptive-v02-final-release-preparation'
$AddedNodes = [System.Collections.Generic.List[object]]::new()
$AddedEdges = [System.Collections.Generic.List[object]]::new()

function Get-Sha([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Invoke-V3([int]$Id, [string]$Method, $Params) {
    $body = ConvertTo-Json -InputObject ([ordered]@{ jsonrpc='2.0'; id=$Id; method=$Method; params=$Params }) -Depth 32 -Compress
    $response = Invoke-WebRequest -UseBasicParsing -Uri $Endpoint -Method Post -ContentType 'application/json' `
        -Headers @{ Accept='application/json, text/event-stream'; Authorization="Bearer $script:Token" } -Body $body -TimeoutSec 20
    $json = $response.Content | ConvertFrom-Json -ErrorAction Stop
    $errorProp = $json.PSObject.Properties['error']
    if ($null -ne $errorProp -and $null -ne $errorProp.Value) { throw "V3 RPC error $($json.error.code): $($json.error.message)" }
    return $json.result
}

function Invoke-Tool([string]$Name, $Arguments) {
    $id = $script:RpcId
    $script:RpcId++
    $result = Invoke-V3 $id 'tools/call' @{ name=$Name; arguments=$Arguments }
    if ($result.isError) {
        $message = (@($result.content | ForEach-Object { $_.text }) -join '; ')
        throw "V3 tool $Name failed: $message"
    }
    return $result
}

function Get-ExistingNode([string]$Key) {
    $script:RpcId++
    $result = Invoke-V3 ($script:RpcId - 1) 'tools/call' @{ name='graph_get_node'; arguments=@{ key=$Key } }
    if ($result.isError) {
        $message = (@($result.content | ForEach-Object { $_.text }) -join '; ')
        if ($message -like "node not found: $Key*") { return $null }
        throw "Could not safely preflight ${Key}: $message"
    }
    return $result.structuredContent
}

function Ensure-Edge([string]$Source, [string]$Target, [string]$Kind, [string]$Rationale) {
    $found = Invoke-Tool 'graph_traverse' @{ start_key=$Source; max_depth=1; edge_kinds=@($Kind) }
    foreach ($hit in @($found.structuredContent.hits)) {
        if ($null -ne $hit.node -and [string]$hit.node.key -ceq $Target) {
            $script:AddedEdges.Add([ordered]@{ source=$Source; target=$Target; kind=$Kind; status='already_present' })
            return
        }
    }
    $null = Invoke-Tool 'graph_link' @{ source_key=$Source; target_key=$Target; kind=$Kind; weight=1.0; rationale=$Rationale }
    $script:AddedEdges.Add([ordered]@{ source=$Source; target=$Target; kind=$Kind; status='created' })
}

if (Test-Path -LiteralPath $Stage) { throw "Preserving existing staging directory; inspect before retry: $Stage" }
if (Test-Path -LiteralPath $ReceiptPath) { throw "Preserving existing ingest receipt; inspect before retry: $ReceiptPath" }
$stageParent = Get-Item -LiteralPath (Split-Path -Parent $Stage) -Force
if (($stageParent.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Allowlist parent is a reparse point.' }

$sourceList = [System.Collections.Generic.List[object]]::new()
$candidateFiles = Get-ChildItem -LiteralPath $Package -File -Recurse | Where-Object { $_.FullName -notmatch '\\target\\' }
foreach ($file in $candidateFiles) {
    $rel = $file.FullName.Substring($Package.Length + 1).Replace('\','/')
    $sourceList.Add([ordered]@{ source=$file.FullName; staged=('candidate/' + $rel); role='candidate_source' })
}
$sourceManifest = Get-Content -Raw (Join-Path $Exp 'GENESIS_TRACK_II_AI_SOURCE_MANIFEST_V01.json') | ConvertFrom-Json -ErrorAction Stop
foreach ($override in $sourceManifest.shared_dependency_overrides) {
    $source = Join-Path $Repo ($override.path -replace '/','\')
    $sourceList.Add([ordered]@{ source=$source; staged=('shared-overrides/' + ($override.path -replace '/','/')); role='shared_dependency_override' })
}
$additional = @(
    @{ file='GENESIS_TRACK_II_AI_EXPLORATORY_AMENDMENT_V01.md'; role='amendment_v01' },
    @{ file='GENESIS_TRACK_II_AI_EXPLORATORY_AMENDMENT_V02.md'; role='amendment_v02' },
    @{ file='GENESIS_TRACK_II_AI_EXECUTION_CONTRACT_V01.md'; role='execution_contract' },
    @{ file='GENESIS_TRACK_II_AI_ROLE_RECRUITMENT_RECEIPT_V02.json'; role='role_receipt_v02' },
    @{ file='GENESIS_TRACK_II_AI_SOURCE_MANIFEST_V01.json'; role='source_manifest' },
    @{ file='GENESIS_TRACK_II_AI_SOURCE_DRIFT_AUDIT_V01.md'; role='source_drift_audit' },
    @{ file='GENESIS_TRACK_II_AI_DEV_PREFLIGHT_RECEIPT_V01.json'; role='dev_preflight' },
    @{ file='GENESIS_TRACK_II_AI_RELEASE_READINESS_V01.md'; role='release_readiness' },
    @{ file='GEN_04_DESCRIPTIVE_V02_FINAL_SOURCE_MANIFEST_V01.json'; role='parent_source_manifest' },
    @{ file='results\genesis_gen04_ai_track2_dev_synthetic_report_v03.json'; role='synthetic_report_v03' }
)
foreach ($item in $additional) {
    $source = Join-Path $Exp $item.file
    $staged = if ($item.file.StartsWith('results\')) { 'results/' + (Split-Path -Leaf $item.file) } else { 'governing/' + $item.file }
    $sourceList.Add([ordered]@{ source=$source; staged=$staged; role=$item.role })
}
$exe = 'D:\phoenix-target-overgraph\genesis-gen04-ai-track2-v01\cargo-target\release\genesis-gen04-descriptive-v02-ai-track2.exe'
$sourceList.Add([ordered]@{ source=$exe; staged='build/release/genesis-gen04-descriptive-v02-ai-track2.exe'; role='release_executable' })

foreach ($row in $sourceList) {
    if (-not (Test-Path -LiteralPath $row.source -PathType Leaf)) { throw "Missing artifact source: $($row.source)" }
    $item = Get-Item -LiteralPath $row.source -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Refusing reparse-point source: $($row.source)" }
}

$null = New-Item -ItemType Directory -Path $Stage
$rows = [System.Collections.Generic.List[object]]::new()
foreach ($row in $sourceList) {
    $destination = Join-Path $Stage ($row.staged -replace '/','\')
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination)
    Copy-Item -LiteralPath $row.source -Destination $destination
    $srcHash = Get-Sha $row.source
    $dstHash = Get-Sha $destination
    if ($srcHash -cne $dstHash) { throw "Local staged-copy hash mismatch: $($row.staged)" }
    $rows.Add([ordered]@{
        role=$row.role; source_path=$row.source; staged_relative_path=$row.staged
        staged_path=$destination; bytes=[long](Get-Item -LiteralPath $destination).Length; sha256=$dstHash
    })
}

$tokenPath = Join-Path $env:LOCALAPPDATA 'KammiV3\worker.token'
if (-not (Test-Path -LiteralPath $tokenPath -PathType Leaf)) { throw 'User-scoped V3 Worker credential is unavailable.' }
$script:Token = [IO.File]::ReadAllText($tokenPath).Trim()
if ([string]::IsNullOrWhiteSpace($script:Token)) { throw 'Worker credential is empty.' }
$health = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 5
if ($health.status -cne 'ok' -or $health.server -cne 'kammi-v3') { throw 'V3 daemon health check failed.' }
$script:RpcId = 1
$listed = Invoke-V3 1 'tools/list' @{}
$script:RpcId = 2
$toolNames = @($listed.tools | ForEach-Object { [string]$_.name })
foreach ($required in @('research_hash_artifact','graph_get_node','graph_upsert_node','graph_link','graph_traverse','graph_checkpoint','graph_verify_consistency','graph_stats')) {
    if ($required -notin $toolNames) { throw "Worker role lacks required scoped operation: $required" }
}

foreach ($row in $rows) {
    $hashed = Invoke-Tool 'research_hash_artifact' @{ path=$row.staged_path }
    if ([string]$hashed.structuredContent.sha256 -cne $row.sha256) { throw "Server hash mismatch for staged artifact $($row.staged_relative_path)" }
    $row['server_sha256'] = [string]$hashed.structuredContent.sha256
    $row['server_bytes'] = [long]$hashed.structuredContent.bytes
}

$manifest = [ordered]@{
    schema='genesis_gen.track2_ai_staging_manifest/v1'; status='DEV_OPEN_HASH_VERIFIED'
    recorded_utc=[DateTime]::UtcNow.ToString('o'); actor=$Actor
    authenticated_backend_role='Worker'; authority_status='proposed'
    purpose='Stage and hash development-only GENESIS Track II AI amendment, candidate, synthetic results, and release-readiness evidence.'
    prospective_inputs_staged=$false; forecast_bodies_staged=$false; sealed_or_protected_material_staged=$false
    source_count=$rows.Count; source_to_staged_hashes_match=$true; server_hashes_match=$true
    staged_root=$Stage; artifacts=@($rows)
}
$manifestPath = Join-Path $Exp 'GENESIS_TRACK_II_AI_STAGING_MANIFEST_V02.json'
[IO.File]::WriteAllText($manifestPath,(ConvertTo-Json -InputObject $manifest -Depth 24),[Text.UTF8Encoding]::new($false))
$manifestStage = Join-Path $Stage 'governing/GENESIS_TRACK_II_AI_STAGING_MANIFEST_V02.json'
Copy-Item -LiteralPath $manifestPath -Destination $manifestStage
$manifestLocalHash = Get-Sha $manifestPath
$manifestServer = Invoke-Tool 'research_hash_artifact' @{ path=$manifestStage }
if ([string]$manifestServer.structuredContent.sha256 -cne $manifestLocalHash) { throw 'Server hash mismatch for staging manifest.' }

$manifestFile = Join-Path $Exp 'GENESIS_TRACK_II_AI_DEV_PREFLIGHT_RECEIPT_V01.json'
$preflightHash = Get-Sha $manifestFile
$specs = [System.Collections.Generic.List[object]]::new()
$specs.Add([ordered]@{
    key=$ExperimentKey; namespace='research'; id='genesis-gen04-track2-ai-development-candidate-v01'; kind='experiment'
    title='GEN-04 Track II AI-exploratory development candidate V01'
    summary='Prospective Track II amendment and separately versioned AI candidate pass synthetic development checks; Track II is exploratory and not human-validated. No prospective construction or evaluation has started; custody and role-isolation boundary remain unverified.'
    authority_status='proposed'; evidence_sha256=$preflightHash; source_uri=$manifestStage
    tags=@('GENESIS','GEN-04','Track-II','AI-adjudicated-exploratory','synthetic-only','no-prospective-execution')
    metadata=[ordered]@{ actor=$Actor; authenticated_backend_role='Worker'; preflight_sha256=$preflightHash; prospective_inputs_opened=$false; technical_role_isolation_verified=$false; custodian_acceptance='pending'; source_drift_overrides=9 }
})
$artifactSpecs = @(
    @{ key='research:genesis-gen04-track2-ai-execution-contract-v01'; id='genesis-gen04-track2-ai-execution-contract-v01'; title='GENESIS Track II AI Execution Contract V01'; role='execution_contract'; file='governing/GENESIS_TRACK_II_AI_EXECUTION_CONTRACT_V01.md' },
    @{ key='research:genesis-gen04-track2-ai-role-recruitment-v02'; id='genesis-gen04-track2-ai-role-recruitment-v02'; title='GENESIS Track II AI Role Recruitment Receipt V02'; role='role_recruitment'; file='governing/GENESIS_TRACK_II_AI_ROLE_RECRUITMENT_RECEIPT_V02.json' },
    @{ key='research:genesis-gen04-track2-ai-source-manifest-v01'; id='genesis-gen04-track2-ai-source-manifest-v01'; title='GENESIS Track II AI Source Manifest V01'; role='source_manifest'; file='governing/GENESIS_TRACK_II_AI_SOURCE_MANIFEST_V01.json' },
    @{ key='research:genesis-gen04-track2-ai-source-drift-audit-v01'; id='genesis-gen04-track2-ai-source-drift-audit-v01'; title='GENESIS Track II AI Source Drift Audit V01'; role='source_drift_audit'; file='governing/GENESIS_TRACK_II_AI_SOURCE_DRIFT_AUDIT_V01.md' },
    @{ key='research:genesis-gen04-track2-ai-dev-preflight-v01'; id='genesis-gen04-track2-ai-dev-preflight-v01'; title='GENESIS Track II AI Development Preflight V01'; role='dev_preflight'; file='governing/GENESIS_TRACK_II_AI_DEV_PREFLIGHT_RECEIPT_V01.json' },
    @{ key='research:genesis-gen04-track2-ai-synthetic-report-v03'; id='genesis-gen04-track2-ai-synthetic-report-v03'; title='GENESIS Track II AI Synthetic Report V03'; role='synthetic_report'; file='results/genesis_gen04_ai_track2_dev_synthetic_report_v03.json' },
    @{ key='research:genesis-gen04-track2-ai-release-readiness-v01'; id='genesis-gen04-track2-ai-release-readiness-v01'; title='GENESIS Track II AI Release Readiness V01'; role='release_readiness'; file='governing/GENESIS_TRACK_II_AI_RELEASE_READINESS_V01.md' },
    @{ key='research:genesis-gen04-track2-ai-release-executable-v01'; id='genesis-gen04-track2-ai-release-executable-v01'; title='GENESIS Track II AI Development Executable V01'; role='release_executable'; file='build/release/genesis-gen04-descriptive-v02-ai-track2.exe' }
)
foreach ($item in $artifactSpecs) {
    $stagedPath = Join-Path $Stage ($item.file -replace '/','\')
    $sha = Get-Sha $stagedPath
    $size = (Get-Item -LiteralPath $stagedPath).Length
    $specs.Add([ordered]@{
        key=$item.key; namespace='research'; id=$item.id; kind='artifact'; title=$item.title
        summary="Hash-verified development artifact for GEN-04 Track II AI-exploratory candidate; role=$($item.role); no prospective source/label/outcome content is included."
        authority_status='proposed'; evidence_sha256=$sha; source_uri=$stagedPath
        tags=@('GENESIS','GEN-04','Track-II','AI-exploratory','development-only','hash-verified')
        metadata=[ordered]@{ artifact_role=$item.role; bytes=[long]$size; sha256=$sha; actor=$Actor; authenticated_backend_role='Worker'; prospective_inputs=$false }
    })
}
$specs.Add([ordered]@{
    key='research:genesis-gen04-track2-ai-staging-manifest-v02'; namespace='research'; id='genesis-gen04-track2-ai-staging-manifest-v02'; kind='artifact'
    title='GENESIS Track II AI Staging Manifest V02'; summary='Local and server-side hashes for development-only Track II AI evidence staged under the Kammi V3 research artifact allowlist.'
    authority_status='proposed'; evidence_sha256=$manifestLocalHash; source_uri=$manifestStage
    tags=@('GENESIS','GEN-04','Track-II','staging-manifest','development-only','hash-verified')
    metadata=[ordered]@{ bytes=[long](Get-Item -LiteralPath $manifestStage).Length; sha256=$manifestLocalHash; actor=$Actor; authenticated_backend_role='Worker'; prospective_inputs=$false }
})

$parent = Get-ExistingNode $ParentKey
if ($null -eq $parent) { throw "Expected parent lineage node is unavailable: $ParentKey" }
foreach ($spec in $specs) {
    $existing = Get-ExistingNode $spec.key
    if ($null -ne $existing -and ([string]$existing.evidence_sha256 -cne [string]$spec.evidence_sha256 -or [string]$existing.authority_status -cne 'proposed')) {
        throw "Conflicting existing V3 node; no new graph writes attempted: $($spec.key)"
    }
}

foreach ($spec in $specs) {
    $existing = Get-ExistingNode $spec.key
    if ($null -ne $existing) { $AddedNodes.Add([ordered]@{ key=$spec.key; status='already_present_exact_evidence' }); continue }
    $result = Invoke-Tool 'graph_upsert_node' $spec
    if ([string]$result.structuredContent.authority_status -cne 'proposed') { throw "Unexpected authority status on $($spec.key)" }
    $AddedNodes.Add([ordered]@{ key=$spec.key; status='created'; content_sha256=[string]$result.structuredContent.content_sha256 })
}

Ensure-Edge $ExperimentKey $ParentKey 'derived_from' 'The AI Track II development candidate is a prospective methodological amendment and adapter derived from the frozen GEN-04 Descriptive V02 preparation lineage.'
foreach ($spec in $specs | Where-Object { $_.key -cne $ExperimentKey }) {
    Ensure-Edge $spec.key $ExperimentKey 'part_of' 'This hash-verified artifact is part of the GEN-04 Track II AI-exploratory development candidate; it does not authorize prospective access or evaluation.'
}
$null = Invoke-Tool 'graph_checkpoint' @{}
$consistency = Invoke-Tool 'graph_verify_consistency' @{}
$stats = Invoke-Tool 'graph_stats' @{}
if (-not [bool]$consistency.structuredContent.consistent) { throw 'V3 graph consistency verification failed after registration.' }

$receipt = [ordered]@{
    schema='genesis_gen.track2_ai_v3_library_ingest_receipt/v1'; status='TRACK2_AI_DEVELOPMENT_LINEAGE_REGISTERED_PROPOSED'
    observed_utc=[DateTime]::UtcNow.ToString('o'); actor=$Actor; authenticated_backend_role='Worker'
    owner_authorized_library_action=$true; worker_scope='research namespace and allowlisted artifact hashing only'
    source_stage=$Stage; manifest_sha256=$manifestLocalHash; server_hashes_match=$true; artifact_file_count=$rows.Count+1
    experiment_key=$ExperimentKey; parent_key=$ParentKey; authority_status='proposed'
    prospective_inputs_opened=$false; forecasts_opened=$false; contender_run=$false; gen05_scored=$false
    custody_role_used=$false; custodian_acceptance='pending'; private_destinations_bound=$false
    technical_role_isolation_verified=$false; gate1_construction_release_bound=$false; gate2_evaluation_release_bound=$false
    source_manifest_sha256=(Get-Sha (Join-Path $Exp 'GENESIS_TRACK_II_AI_SOURCE_MANIFEST_V01.json'))
    preflight_sha256=$preflightHash; v3_stats_after=$stats.structuredContent; graph_consistency=$consistency.structuredContent
    registered_nodes=@($AddedNodes); lineage_edges=@($AddedEdges)
}
[IO.File]::WriteAllText($ReceiptPath,(ConvertTo-Json -InputObject $receipt -Depth 24),[Text.UTF8Encoding]::new($false))

$reindex = Invoke-WebRequest -UseBasicParsing -Uri $GatewayReindex -Method Post -ContentType 'application/json' `
    -Headers @{ Host='127.0.0.1:4196' } -Body '{}' -TimeoutSec 120
$indexReport = $reindex.Content | ConvertFrom-Json -ErrorAction Stop
$receipt.reindex_status = 'completed'
$receipt.reindex_counts = $indexReport
[IO.File]::WriteAllText($ReceiptPath,(ConvertTo-Json -InputObject $receipt -Depth 24),[Text.UTF8Encoding]::new($false))
$finalReindex = Invoke-WebRequest -UseBasicParsing -Uri $GatewayReindex -Method Post -ContentType 'application/json' `
    -Headers @{ Host='127.0.0.1:4196' } -Body '{}' -TimeoutSec 120
$finalIndexReport = $finalReindex.Content | ConvertFrom-Json -ErrorAction Stop
$script:Token = $null

[pscustomobject]@{
    status=$receipt.status; actor=$Actor; backend_role='Worker'; artifacts=$rows.Count+1
    proposed_nodes=$specs.Count; graph_consistent=[bool]$consistency.structuredContent.consistent
    library_reindex='completed'; library_reindex_counts=$finalIndexReport; stage_root=$Stage; receipt_path=$ReceiptPath
    receipt_sha256=(Get-Sha $ReceiptPath); prospective_inputs_opened=$false
} | ConvertTo-Json -Depth 8 -Compress
