#Requires -Version 5.1
<#
.SYNOPSIS
Non-admin verification probe after running Split-KammiV3TrustBoundaryTokens-v01.ps1.
Verifies BOTH:
  (a) Negative host isolation: normal user CANNOT read custody.token, reader.token, tokens.json, or Run-KammiV3.ps1
  (b) Positive Worker MCP isolation: normal user CAN use worker.token for graph_stats and CANNOT invoke custody_* or mutate custody:* / Verified.
#>
[CmdletBinding()]
param(
    [string]$Endpoint = "http://127.0.0.1:4193/mcp",
    [string]$ServerDir = "C:\ProgramData\KammiV3\server",
    [string]$LauncherPath = "C:\ProgramData\KammiV3\Run-KammiV3.ps1",
    [string]$UserWorkerTokenPath = (Join-Path $env:LOCALAPPDATA "KammiV3\worker.token")
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Invoke-KammiMcp {
    param(
        [Parameter(Mandatory = $true)][string]$Token,
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][hashtable]$Params,
        [int]$Id = 1
    )
    $body = @{
        jsonrpc = "2.0"
        id      = $Id
        method  = $Method
        params  = $Params
    } | ConvertTo-Json -Depth 10
    $headers = @{
        "Authorization" = "Bearer $Token"
        "Content-Type"  = "application/json"
    }
    $resp = Invoke-RestMethod -Uri $Endpoint -Method Post -Headers $headers -Body $body
    return $resp
}

$checks = [System.Collections.Generic.List[object]]::new()

# 1. Confirm protected files are unreadable by current normal user
foreach ($secretPath in @(
    (Join-Path $ServerDir "custody.token"),
    (Join-Path $ServerDir "reader.token"),
    $LauncherPath
)) {
    $denied = $false
    $detail = ""
    try {
        $null = Get-Content -LiteralPath $secretPath -Raw -ErrorAction Stop
        $detail = "UNEXPECTED_READ_SUCCEEDED"
    }
    catch {
        $denied = $true
        $detail = $_.Exception.GetType().Name
    }
    $checks.Add([pscustomobject]@{
        check  = "host_deny_read:$secretPath"
        passed = $denied
        detail = $detail
    })
}

# 2. Confirm monolithic tokens.json is absent
$monolithAbsent = -not (Test-Path -LiteralPath (Join-Path $ServerDir "tokens.json"))
$checks.Add([pscustomobject]@{
    check  = "monolithic_tokens_json_retired"
    passed = $monolithAbsent
    detail = if ($monolithAbsent) { "absent" } else { "STILL_PRESENT" }
})

# 3. Read user-scoped worker.token and verify Worker RPC boundaries
if (-not (Test-Path -LiteralPath $UserWorkerTokenPath)) {
    throw "Missing user worker token file at $UserWorkerTokenPath"
}
$workerToken = (Get-Content -LiteralPath $UserWorkerTokenPath -Raw -Encoding UTF8).Trim()

$stats = Invoke-KammiMcp -Token $workerToken -Method "tools/call" -Params @{
    name      = "graph_stats"
    arguments = @{}
} -Id 1
$checks.Add([pscustomobject]@{
    check  = "worker_token_graph_stats"
    passed = ($null -ne $stats.result -and -not $stats.result.isError)
    detail = if ($null -ne $stats.error) { $stats.error.message } else { "ok" }
})

# Worker MUST be denied custody_promote_claim (-32003)
$custodyDeny = Invoke-KammiMcp -Token $workerToken -Method "tools/call" -Params @{
    name      = "custody_promote_claim"
    arguments = @{
        key              = "research:nonexistent-probe"
        authority_status = "verified"
        evidence_sha256  = ("a" * 64)
    }
} -Id 2
$checks.Add([pscustomobject]@{
    check  = "worker_denied_custody_promote_claim"
    passed = ($null -ne $custodyDeny.error -and $custodyDeny.error.code -eq -32003)
    detail = if ($null -ne $custodyDeny.error) { "code=$($custodyDeny.error.code)" } else { "UNEXPECTED_ALLOW" }
})

# Worker MUST be denied writing Verified directly (-32003)
$verifiedDeny = Invoke-KammiMcp -Token $workerToken -Method "tools/call" -Params @{
    name      = "graph_upsert_node"
    arguments = @{
        namespace        = "research"
        id               = "token-split-authority-probe"
        kind             = "fact"
        title            = "Probe"
        summary          = "Must fail"
        authority_status = "verified"
        evidence_sha256  = ("b" * 64)
    }
} -Id 3
$checks.Add([pscustomobject]@{
    check  = "worker_denied_verified_upsert"
    passed = ($null -ne $verifiedDeny.error -and $verifiedDeny.error.code -eq -32003)
    detail = if ($null -ne $verifiedDeny.error) { "code=$($verifiedDeny.error.code)" } else { "UNEXPECTED_ALLOW" }
})

# Reader Gateway must remain healthy if active on 127.0.0.1:4194
try {
    $gw = Invoke-RestMethod -Uri "http://127.0.0.1:4194/health" -TimeoutSec 2
    $checks.Add([pscustomobject]@{
        check  = "reader_gateway_preserved"
        passed = ($gw.status -ceq "ok")
        detail = [string]$gw.service
    })
}
catch {
    $checks.Add([pscustomobject]@{
        check  = "reader_gateway_preserved"
        passed = $false
        detail = $_.Exception.Message
    })
}

$failedCount = @($checks | Where-Object { -not $_.passed }).Count
[pscustomobject]@{
    schema       = "kammi-v3-token-split-verification/v1"
    all_passed   = ($failedCount -eq 0)
    failed_count = $failedCount
    checks       = $checks
} | ConvertTo-Json -Depth 5

if ($failedCount -gt 0) {
    exit 1
}
