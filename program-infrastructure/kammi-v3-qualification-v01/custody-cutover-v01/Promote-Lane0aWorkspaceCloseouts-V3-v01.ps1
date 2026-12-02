#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$EndpointUrl = 'http://127.0.0.1:4193/mcp'
$HealthUrl = 'http://127.0.0.1:4193/health'
$V3TokensJsonPath = 'C:\ProgramData\KammiV3\server\tokens.json'

$ScriptDir = $PSScriptRoot
$RepoRoot = [IO.Path]::GetFullPath((Join-Path $ScriptDir '..\..\..'))
$PayloadPath = Join-Path $RepoRoot 'program-infrastructure\kammi-v3-qualification-v01\lane-0a-v3-registration-v01\LANE-0A-V3-GRAPH-PAYLOAD-v01.json'
$ReceiptPath = Join-Path $ScriptDir 'lane-0a-custody-promotion-receipt-v01.json'

$PromotableResearchIds = @(
    'bank-06-dsa-01-v1-3',
    'eng-idx-01',
    'osg-03-g9',
    'wtns-008-qual-v01-1',
    'neon-s02-d3a-v2-d3b-v2',
    'phoenix-qps-revc-owner-closeout',
    'fas-s12-v02',
    'blackbox-theory-canonical-registry-v01'
)

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run Promote-Lane0aWorkspaceCloseouts-V3-v01.ps1 from 64-bit Administrator Windows PowerShell 5.1 (needs custody_token).'
    }
}

function Invoke-V3Mcp {
    param([Parameter(Mandatory)][string]$Token, [Parameter(Mandatory)][int]$Id, [Parameter(Mandatory)][string]$Method, [Parameter(Mandatory)]$Params)
    $payload = ([ordered]@{ jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params } | ConvertTo-Json -Depth 16 -Compress)
    $resp = Invoke-WebRequest -UseBasicParsing -Uri $EndpointUrl -Method Post `
        -ContentType 'application/json' `
        -Headers @{ Accept = 'application/json, text/event-stream'; Authorization = "Bearer $Token" } `
        -Body $payload -TimeoutSec 10
    $json = $resp.Content | ConvertFrom-Json -ErrorAction Stop
    if ($null -ne $json.PSObject.Properties['error'] -and $null -ne $json.error) {
        throw ("V3 MCP error {0}: {1}" -f $json.error.code, $json.error.message)
    }
    if ($null -ne $json.result -and $null -ne $json.result.PSObject.Properties['isError'] -and $json.result.isError) {
        $msg = ($json.result.content | ForEach-Object { $_.text }) -join '; '
        throw "V3 tool error: $msg"
    }
    return $json.result
}

Assert-Administrator
if (Test-Path -LiteralPath $ReceiptPath -PathType Leaf) {
    throw "Custody promotion receipt already exists; preserving it: $ReceiptPath"
}

$health = Invoke-RestMethod -Uri $HealthUrl -TimeoutSec 5
if ($health.status -cne 'ok') { throw 'Kammi V3 daemon is not healthy on 127.0.0.1:4193.' }

$v3Tokens = Get-Content -Raw -LiteralPath $V3TokensJsonPath -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
$custodyToken = [string]$v3Tokens.custody_token
if ([string]::IsNullOrWhiteSpace($custodyToken)) {
    throw 'custody_token not found in C:\ProgramData\KammiV3\server\tokens.json.'
}

$payload = Get-Content -Raw -LiteralPath $PayloadPath -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
$payloadSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $PayloadPath).Hash.ToLowerInvariant()

# Verify local closeout manifest hashes before Custody intake promotion
$nodeById = @{}
foreach ($node in $payload.nodes) {
    $nodeById[[string]$node.id] = $node
    $srcPath = if ([IO.Path]::IsPathRooted([string]$node.source_uri)) { [string]$node.source_uri } else { Join-Path $RepoRoot ([string]$node.source_uri -replace '/', '\') }
    if (-not (Test-Path -LiteralPath $srcPath -PathType Leaf)) { throw "Missing source file: $srcPath" }
    $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $srcPath).Hash.ToLowerInvariant()
    if ($node.id -ceq 'fas-s12-v02') {
        $ext = (Get-FileHash -Algorithm SHA256 -LiteralPath 'D:\codex-runs\fas-s12-observer-plane-causal-dependence-v01\run-v02\execution-receipt-v02.json').Hash.ToLowerInvariant()
        if ($actual -cne [string]$node.metadata.binding_receipt_sha256 -or $ext -cne [string]$node.evidence_sha256) {
            throw 'FAS-S12 v02 hash verification failed.'
        }
    } elseif ($node.id -ceq 'blackbox-theory-canonical-registry-v01') {
        $osg = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $RepoRoot 'experiments\bonsai-05-osg\experiments\osg-03-g9\OSG-03-G9-CAPABILITY-AND-BBT-REGISTRY.json')).Hash.ToLowerInvariant()
        if ($actual -cne [string]$node.metadata.canonical_doc_sha256 -or $osg -cne [string]$node.evidence_sha256) {
            throw 'BBT canonical registry hash verification failed.'
        }
    } elseif ($actual -cne [string]$node.evidence_sha256) {
        throw "Hash verification failed for $($node.id)."
    }
}

try {
    $rpcId = 1
    $null = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'initialize' -Params @{
        protocolVersion = '2025-03-26'; capabilities = @{}; clientInfo = @{ name = 'lane0a-custody-promoter'; version = '1.0' }
    }

    # Mint supporting Custody intake receipt node bound to LANE-0A-V3-GRAPH-PAYLOAD-v01.json
    $intakeReceipt = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'custody'
            id = 'lane-0a-workspace-intake-receipt-v01'
            kind = 'receipt'
            title = 'Lane 0a Post-Nov-22 Closeouts Custody Intake Receipt'
            summary = 'Custody-verified intake of BANK-06 v1.3, 5 post-Nov-22 closeouts (ENG-IDX-01, OSG-03-G9, WTNS-008-QUAL, Neon S02-D3a-v2/D3b-v2, Phoenix QPS RevC), FAS-S12 v02, and BBT canonical registry into V3 sole custody.'
            tags = @('lane0a', 'custody-intake', 'v3-sole-custody')
            evidence_sha256 = $payloadSha256
            source_uri = 'program-infrastructure/kammi-v3-qualification-v01/lane-0a-v3-registration-v01/LANE-0A-V3-GRAPH-PAYLOAD-v01.json'
            metadata = @{ payload_sha256 = $payloadSha256; verified_node_count = $PromotableResearchIds.Count }
        }
    }
    $intakeKey = [string]$intakeReceipt.structuredContent.key

    $promoted = @()
    foreach ($id in $PromotableResearchIds) {
        $node = $nodeById[$id]
        $key = "$($node.namespace):$($node.id)"

        # Update workspace-only tag/custody_state to V3_INGESTED_AND_CUSTODY_VERIFIED where applicable
        $newTags = @($node.tags | Where-Object { $_ -cne 'workspace-only-pending-v3' })
        if ('v3-custody-verified' -notin $newTags) { $newTags += 'v3-custody-verified' }
        $metaCopy = [ordered]@{}
        foreach ($prop in $node.metadata.PSObject.Properties) {
            if ($prop.Name -ceq 'custody_state') {
                $metaCopy['custody_state'] = 'V3_INGESTED_AND_CUSTODY_VERIFIED'
            } else {
                $metaCopy[$prop.Name] = $prop.Value
            }
        }
        $metaCopy['v3_custody_intake_key'] = $intakeKey

        $null = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
            name = 'graph_upsert_node'
            arguments = @{
                namespace = [string]$node.namespace
                id = [string]$node.id
                kind = [string]$node.kind
                title = [string]$node.title
                summary = [string]$node.summary
                tags = $newTags
                evidence_sha256 = [string]$node.evidence_sha256
                source_uri = [string]$node.source_uri
                metadata = $metaCopy
            }
        }

        $promo = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
            name = 'custody_promote_claim'
            arguments = @{
                key = $key
                authority_status = 'verified'
                evidence_sha256 = [string]$node.evidence_sha256
                supporting_receipt_key = $intakeKey
            }
        }
        $promoted += [ordered]@{
            key = $key
            authority_status = [string]$promo.structuredContent.authority_status
            evidence_sha256 = [string]$promo.structuredContent.evidence_sha256
        }
    }

    $ckpt = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_checkpoint'; arguments = @{} }
    $cons = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }
    $stats = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_stats'; arguments = @{} }

    $receipt = [ordered]@{
        schema = 'kammi.lane0a.custody_promotion_receipt.v1'
        status = 'LANE_0A_V3_CUSTODY_VERIFIED_AND_CHECKPOINTED'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        intake_receipt_key = $intakeKey
        payload_sha256 = $payloadSha256
        promoted_records = $promoted
        checkpointed = $ckpt.structuredContent.checkpointed
        consistency = $cons.structuredContent
        stats = $stats.structuredContent
    }
    [IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
    Write-Output "LANE0A_PROMOTED_OK count=$($promoted.Count) consistent=$($cons.structuredContent.consistent) receipt=$ReceiptPath"
} finally {
    $custodyToken = $null
}
