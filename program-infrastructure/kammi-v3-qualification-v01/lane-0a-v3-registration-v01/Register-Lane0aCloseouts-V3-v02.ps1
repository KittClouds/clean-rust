#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$EndpointUrl = 'http://127.0.0.1:4193/mcp'
$HealthUrl = 'http://127.0.0.1:4193/health'
$ExpectedDaemonPath = 'C:\Program Files\KammiV3\bin\kammid.exe'
$ExpectedDaemonSha256 = '15cd08a20761ab1de9e365103c23a964ef4a1e416de5e9d19d7f09b652f90554'
$ExpectedWorkerTokenSha256 = '13e5666062cb4dea1e0dd8a76e4b47c9d255f8695a457f55457c4d8191059a05'
$ProtectedTokenFile = 'C:\ProgramData\KammiV3\server\tokens.json'

$ScriptDir = $PSScriptRoot
$RepoRoot = [IO.Path]::GetFullPath((Join-Path $ScriptDir '..\..\..'))
$PayloadPath = Join-Path $ScriptDir 'LANE-0A-V3-GRAPH-PAYLOAD-v01.json'
$PriorReceiptPath = Join-Path $ScriptDir 'LANE-0A-V3-REGISTRATION-RECEIPT-v01.json'
$ReceiptPath = Join-Path $ScriptDir 'LANE-0A-V3-REGISTRATION-RECEIPT-v02.json'

function Get-Sha256Hex {
    param([Parameter(Mandatory)][string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function Resolve-WorkerToken {
    $envTok = [Environment]::GetEnvironmentVariable('KAMMI_V3_WORKER_TOKEN')
    if (-not [string]::IsNullOrWhiteSpace($envTok)) {
        return $envTok.Trim()
    }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Worker role required: set KAMMI_V3_WORKER_TOKEN or run from Administrator PowerShell to read protected tokens.json.'
    }
    if (-not (Test-Path -LiteralPath $ProtectedTokenFile -PathType Leaf)) {
        throw "Protected V3 token store not found: $ProtectedTokenFile"
    }
    $parsed = Get-Content -Raw -LiteralPath $ProtectedTokenFile -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    foreach ($prop in $parsed.PSObject.Properties) {
        $val = [string]$prop.Value
        if (-not [string]::IsNullOrEmpty($val) -and (Get-Sha256Hex -Text $val) -ceq $ExpectedWorkerTokenSha256) {
            return $val
        }
    }
    throw 'Could not match expected Worker token digest inside protected tokens.json.'
}

function Invoke-V3Mcp {
    param(
        [Parameter(Mandatory)][string]$Token,
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][string]$Method,
        [Parameter(Mandatory)]$Params,
        [switch]$AllowToolError
    )
    $payload = ([ordered]@{
        jsonrpc = '2.0'
        id = $Id
        method = $Method
        params = $Params
    } | ConvertTo-Json -Depth 16 -Compress)
    $resp = Invoke-WebRequest -UseBasicParsing -Uri $EndpointUrl -Method Post `
        -ContentType 'application/json' `
        -Headers @{
            Accept = 'application/json, text/event-stream'
            Authorization = "Bearer $Token"
        } `
        -Body $payload -TimeoutSec 10
    $json = $resp.Content | ConvertFrom-Json -ErrorAction Stop
    if ($null -ne $json.PSObject.Properties['error'] -and $null -ne $json.error) {
        throw ("MCP error {0} on {1}: {2}" -f $json.error.code, $Method, $json.error.message)
    }
    if (-not $AllowToolError -and $null -ne $json.result -and $null -ne $json.result.PSObject.Properties['isError'] -and $json.result.isError) {
        $errText = if ($json.result.content) { ($json.result.content | ForEach-Object { $_.text }) -join '; ' } else { 'unknown tool error' }
        throw ("Tool error on {0}: {1}" -f $Method, $errText)
    }
    return $json.result
}

function Test-NodeExists {
    param([Parameter(Mandatory)][string]$Token, [Parameter(Mandatory)][ref]$RpcId, [Parameter(Mandatory)][string]$Key)
    $idVal = $RpcId.Value
    $RpcId.Value = $idVal + 1
    $res = Invoke-V3Mcp -Token $Token -Id $idVal -Method 'tools/call' -Params @{
        name = 'graph_get_node'
        arguments = @{ key = $Key }
    } -AllowToolError
    if ($null -ne $res.PSObject.Properties['isError'] -and $res.isError) {
        return $false
    }
    return ($null -ne $res.structuredContent -and [string]$res.structuredContent.key -ceq $Key)
}

function Test-EdgeExists {
    param(
        [Parameter(Mandatory)][string]$Token,
        [Parameter(Mandatory)][ref]$RpcId,
        [Parameter(Mandatory)][string]$SourceKey,
        [Parameter(Mandatory)][string]$TargetKey,
        [Parameter(Mandatory)][string]$Kind
    )
    $idVal = $RpcId.Value
    $RpcId.Value = $idVal + 1
    $res = Invoke-V3Mcp -Token $Token -Id $idVal -Method 'tools/call' -Params @{
        name = 'graph_traverse'
        arguments = @{
            start_key = $SourceKey
            max_depth = 1
            edge_kinds = @($Kind)
        }
    } -AllowToolError
    if ($null -ne $res.PSObject.Properties['isError'] -and $res.isError) {
        return $false
    }
    foreach ($hit in @($res.structuredContent.hits)) {
        if ($null -ne $hit.node -and [string]$hit.node.key -ceq $TargetKey) {
            return $true
        }
    }
    return $false
}

if (Test-Path -LiteralPath $ReceiptPath -PathType Leaf) {
    throw "v02 registration receipt already exists; preserving it: $ReceiptPath"
}

$health = Invoke-RestMethod -Uri $HealthUrl -TimeoutSec 5
if ($health.status -cne 'ok' -or $health.server -cne 'kammi-v3') {
    throw 'Kammi V3 health check did not return ok.'
}
$listeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction Stop)
if ($listeners.Count -ne 1) { throw 'Expected exactly one loopback listener on 127.0.0.1:4193.' }
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $ExpectedDaemonPath).Hash.ToLowerInvariant() -cne $ExpectedDaemonSha256) {
    throw 'Installed kammid.exe hash mismatch.'
}

$payload = Get-Content -Raw -LiteralPath $PayloadPath -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
foreach ($node in $payload.nodes) {
    $candidatePath = if ([IO.Path]::IsPathRooted([string]$node.source_uri)) {
        [string]$node.source_uri
    } else {
        Join-Path $RepoRoot ([string]$node.source_uri -replace '/', '\')
    }
    if (-not (Test-Path -LiteralPath $candidatePath -PathType Leaf)) {
        throw "Bound source_uri missing: $candidatePath"
    }
    $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $candidatePath).Hash.ToLowerInvariant()
    if ($node.id -ceq 'fas-s12-v02') {
        if ($actual -cne [string]$node.metadata.binding_receipt_sha256) {
            throw "FAS-S12 binding receipt SHA-256 mismatch: expected $($node.metadata.binding_receipt_sha256), got $actual"
        }
        $extPath = 'D:\codex-runs\fas-s12-observer-plane-causal-dependence-v01\run-v02\execution-receipt-v02.json'
        if (-not (Test-Path -LiteralPath $extPath -PathType Leaf)) {
            throw "Missing external FAS-S12 receipt: $extPath"
        }
        $extHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $extPath).Hash.ToLowerInvariant()
        if ($extHash -cne [string]$node.evidence_sha256) {
            throw "FAS-S12 external execution-receipt-v02 SHA-256 mismatch: expected $($node.evidence_sha256), got $extHash"
        }
    } elseif ($node.id -ceq 'blackbox-theory-canonical-registry-v01') {
        if ($actual -cne [string]$node.metadata.canonical_doc_sha256) {
            throw "BBT canonical doc SHA-256 mismatch: expected $($node.metadata.canonical_doc_sha256), got $actual"
        }
        $osgBbtPath = Join-Path $RepoRoot 'experiments\bonsai-05-osg\experiments\osg-03-g9\OSG-03-G9-CAPABILITY-AND-BBT-REGISTRY.json'
        if (-not (Test-Path -LiteralPath $osgBbtPath -PathType Leaf)) {
            throw "Missing OSG-03-G9 BBT registry source: $osgBbtPath"
        }
        $osgBbtHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $osgBbtPath).Hash.ToLowerInvariant()
        if ($osgBbtHash -cne [string]$node.evidence_sha256) {
            throw "OSG-03-G9 BBT registry SHA-256 mismatch: expected $($node.evidence_sha256), got $osgBbtHash"
        }
    } else {
        if ($actual -cne [string]$node.evidence_sha256) {
            throw "SHA-256 mismatch for $($node.id): expected $($node.evidence_sha256), got $actual"
        }
    }
}

$token = Resolve-WorkerToken
try {
    $rpcId = 1
    $null = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'initialize' -Params @{
        protocolVersion = '2025-03-26'
        capabilities = @{}
        clientInfo = @{ name = 'lane0a-v3-delta-registrar'; version = '2.0' }
    }
    $list = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/list' -Params @{}
    $toolNames = @($list.tools | ForEach-Object { [string]$_.name })
    if ('graph_upsert_node' -notin $toolNames -or 'graph_record_pain' -notin $toolNames -or 'graph_checkpoint' -notin $toolNames) {
        throw 'Token does not expose Worker write tools (graph_upsert_node / graph_record_pain / graph_checkpoint).'
    }

    $upserted = @()
    foreach ($node in $payload.nodes) {
        $args = [ordered]@{
            namespace = [string]$node.namespace
            id = [string]$node.id
            kind = [string]$node.kind
            title = [string]$node.title
            summary = [string]$node.summary
            tags = @($node.tags)
            evidence_sha256 = [string]$node.evidence_sha256
            source_uri = [string]$node.source_uri
            metadata = $node.metadata
        }
        $res = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_upsert_node'; arguments = $args }
        $upserted += [ordered]@{
            key = [string]$res.structuredContent.key
            content_sha256 = [string]$res.structuredContent.content_sha256
            custody_state = if ($node.metadata.PSObject.Properties['custody_state']) { [string]$node.metadata.custody_state } else { $null }
        }
    }

    $pains = @()
    foreach ($pain in $payload.pain_signals) {
        $painKey = "agent:pain:$($pain.id -replace '^pain:', '')"
        if (Test-NodeExists -Token $token -RpcId ([ref]$rpcId) -Key $painKey) {
            $pains += [ordered]@{ key = $painKey; status = 'skipped_already_present' }
            continue
        }
        $args = [ordered]@{
            id = [string]$pain.id
            title = [string]$pain.title
            lesson = [string]$pain.lesson
            targets = @($pain.targets)
            tags = @($pain.tags)
        }
        $res = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_record_pain'; arguments = $args }
        $pains += [ordered]@{ key = [string]$res.structuredContent.pain_node.key; status = 'created'; edge_count = @($res.structuredContent.edges).Count }
    }

    $links = @()
    foreach ($edge in $payload.links) {
        $src = [string]$edge.source_key
        $tgt = [string]$edge.target_key
        $kind = [string]$edge.kind
        if (Test-EdgeExists -Token $token -RpcId ([ref]$rpcId) -SourceKey $src -TargetKey $tgt -Kind $kind) {
            $links += [ordered]@{ source_key = $src; target_key = $tgt; kind = $kind; status = 'skipped_already_present' }
            continue
        }
        $args = [ordered]@{
            source_key = $src
            target_key = $tgt
            kind = $kind
            weight = [double]$edge.weight
            rationale = [string]$edge.rationale
        }
        $res = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_link'; arguments = $args }
        $links += [ordered]@{ source_key = $src; target_key = $tgt; kind = $kind; status = 'created' }
    }

    $ckpt = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_checkpoint'; arguments = @{} }
    $cons = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }
    $stats = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_stats'; arguments = @{} }

    $receipt = [ordered]@{
        schema = 'kammi.lane0a.v3_registration_receipt.v2'
        status = 'LANE_0A_V3_DELTA_REGISTERED_AND_CHECKPOINTED'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        endpoint = $EndpointUrl
        daemon_sha256 = $ExpectedDaemonSha256
        prior_receipt_sha256 = if (Test-Path -LiteralPath $PriorReceiptPath) { (Get-FileHash -Algorithm SHA256 -LiteralPath $PriorReceiptPath).Hash.ToLowerInvariant() } else { $null }
        payload_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $PayloadPath).Hash.ToLowerInvariant()
        upserted_nodes = $upserted
        pain_signals = $pains
        links = $links
        checkpointed = $ckpt.structuredContent.checkpointed
        consistency = $cons.structuredContent
        stats = $stats.structuredContent
    }
    [IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
    Write-Output "LANE_0A_V3_V02_OK nodes=$($upserted.Count) rev=$($stats.structuredContent.revision) total_nodes=$($stats.structuredContent.node_count) total_edges=$($stats.structuredContent.edge_count) receipt=$ReceiptPath"
} finally {
    $token = $null
}
