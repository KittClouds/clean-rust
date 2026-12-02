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
$ReceiptPath = Join-Path $ScriptDir 'LANE-0A-V3-REGISTRATION-RECEIPT-v01.json'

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
        [Parameter(Mandatory)]$Params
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
    if ($null -ne $json.result -and $null -ne $json.result.PSObject.Properties['isError'] -and $json.result.isError) {
        $errText = if ($json.result.content) { ($json.result.content | ForEach-Object { $_.text }) -join '; ' } else { 'unknown tool error' }
        throw ("Tool error on {0}: {1}" -f $Method, $errText)
    }
    return $json.result
}

if (Test-Path -LiteralPath $ReceiptPath -PathType Leaf) {
    throw "Registration receipt already exists; preserving it: $ReceiptPath"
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
    if ($node.id -cne 'blackbox-theory-canonical-registry-v01' -and $node.id -cne 'fas-s12-v02') {
        $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $candidatePath).Hash.ToLowerInvariant()
        if ($actual -cne [string]$node.evidence_sha256) {
            throw "SHA-256 mismatch for $($node.id): expected $($node.evidence_sha256), got $actual"
        }
    }
}

$token = Resolve-WorkerToken
try {
    $rpcId = 1
    $init = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'initialize' -Params @{
        protocolVersion = '2025-03-26'
        capabilities = @{}
        clientInfo = @{ name = 'lane0a-v3-registrar'; version = '1.0' }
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
        $upserted += [ordered]@{ key = [string]$res.structuredContent.key; content_sha256 = [string]$res.structuredContent.content_sha256 }
    }

    $pains = @()
    foreach ($pain in $payload.pain_signals) {
        $args = [ordered]@{
            id = [string]$pain.id
            title = [string]$pain.title
            lesson = [string]$pain.lesson
            targets = @($pain.targets)
            tags = @($pain.tags)
        }
        $res = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_record_pain'; arguments = $args }
        $pains += [ordered]@{ key = [string]$res.structuredContent.pain_node.key; edge_count = @($res.structuredContent.edges).Count }
    }

    $links = @()
    foreach ($edge in $payload.links) {
        $args = [ordered]@{
            source_key = [string]$edge.source_key
            target_key = [string]$edge.target_key
            kind = [string]$edge.kind
            weight = [double]$edge.weight
            rationale = [string]$edge.rationale
        }
        $res = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_link'; arguments = $args }
        $links += [ordered]@{ source_key = [string]$edge.source_key; target_key = [string]$edge.target_key; kind = [string]$edge.kind }
    }

    $ckpt = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_checkpoint'; arguments = @{} }
    $cons = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }
    $stats = Invoke-V3Mcp -Token $token -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_stats'; arguments = @{} }

    $receipt = [ordered]@{
        schema = 'kammi.lane0a.v3_registration_receipt.v1'
        status = 'LANE_0A_V3_GRAPH_REGISTERED_AND_CHECKPOINTED'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        endpoint = $EndpointUrl
        daemon_sha256 = $ExpectedDaemonSha256
        payload_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $PayloadPath).Hash.ToLowerInvariant()
        upserted_nodes = $upserted
        recorded_pain_signals = $pains
        created_links = $links
        checkpointed = $ckpt.structuredContent.checkpointed
        consistency = $cons.structuredContent
        stats = $stats.structuredContent
    }
    [IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
    Write-Output "LANE_0A_V3_OK nodes=$($upserted.Count) pains=$($pains.Count) links=$($links.Count) receipt=$ReceiptPath"
} finally {
    $token = $null
}
