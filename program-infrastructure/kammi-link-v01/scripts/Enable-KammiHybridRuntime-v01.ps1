#Requires -Version 5.1
[CmdletBinding()]
param(
    [switch] $CheckOnly,
    [string] $HybridStoreDir = (Join-Path $env:LOCALAPPDATA 'KammiHybridRuntime\fob01-operational')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$expected = 'C:\code land\clean-rust\program-infrastructure\kammi-link-v01\target\release\kammi-link-gateway.exe'
$candidate = 'D:\cargo-targets\kammi-link-v01-p4\release\kammi-link-gateway.exe'
$origin = 'https://kammi-link.kittcloudworx.dpdns.org'
$health = 'http://127.0.0.1:4196/health'
$dataDir = Join-Path $env:LOCALAPPDATA 'KammiLinkV01'
$hybridStore = $HybridStoreDir

$expectedOldHash = '3282B8C1FCC61B4DDA4B32A54A66D6103DB7F38BB014243A49F1AA78428191B8'
$expectedNewHash = '241418B21F8DD406BE3FCB8585DB0C678E17BDE6D8D762E69570ECE59F30A76A'

$before = Invoke-RestMethod -Uri $health -TimeoutSec 5
if ($before.status -cne 'ok' -or $before.library_enabled -ne $true) {
    throw 'Unexpected live gateway health'
}

$active = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen)
if ($active.Count -ne 1) {
    throw 'Expected one exact gateway listener on 127.0.0.1:4196'
}
$oldProc = Get-Process -Id $active[0].OwningProcess
$live = Get-CimInstance Win32_Process -Filter "ProcessId=$($oldProc.Id)"
if ($live.ExecutablePath -ine $expected -or -not $live.CommandLine.StartsWith('"' + $live.ExecutablePath + '" ', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Existing gateway executable or command line identity differs.'
}

$oldHash = (Get-FileHash -LiteralPath $expected -Algorithm SHA256).Hash
$newHash = (Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash
if ($oldHash -cne $expectedOldHash) {
    throw "Predecessor gateway hash mismatch: $oldHash"
}
if ($newHash -cne $expectedNewHash) {
    throw "Staged candidate gateway hash mismatch: $newHash"
}
if (-not (Test-Path -LiteralPath (Join-Path $hybridStore 'CURRENT.json') -PathType Leaf)) {
    throw "Verified P4 generation CURRENT.json missing under $hybridStore"
}

$baseArgs = "--bind `"127.0.0.1:4196`" --data-dir `"$dataDir`" --public-origin `"$origin`""
$hybridArgs = "$baseArgs --enable-hybrid-runtime-exp --hybrid-store-dir `"$hybridStore`""

if ($CheckOnly) {
    [pscustomobject]@{
        status = 'HYBRID_ACTIVATION_PREFLIGHT_PASS'
        predecessor_sha256 = $oldHash.ToLowerInvariant()
        candidate_sha256 = $newHash.ToLowerInvariant()
        hybrid_store = $hybridStore
        launch_args = $hybridArgs
    } | ConvertTo-Json -Compress
    return
}

$stage = "$expected.hybrid-stage-$([Guid]::NewGuid().ToString('n'))"
$backup = "$expected.pre-hybrid-$([DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ'))"
Copy-Item -LiteralPath $candidate -Destination $stage
if ((Get-FileHash -LiteralPath $stage -Algorithm SHA256).Hash -cne $newHash) {
    throw 'Staged release hash mismatch.'
}

$stopped = $false
$swapped = $false
$replacement = $null

function Start-Gateway([string] $ArgString) {
    Start-Process -FilePath $expected -ArgumentList $ArgString -WindowStyle Hidden -PassThru
}

function Wait-Gateway([int] $GatewayPid, [bool] $ExpectHybrid) {
    for ($i = 0; $i -lt 100; $i++) {
        try {
            $now = Invoke-RestMethod -Uri $health -TimeoutSec 2
            $listen = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen)
            if ($now.status -ceq 'ok' -and $now.library_enabled -eq $true -and $now.hybrid_runtime_exp_enabled -eq $ExpectHybrid -and $listen.Count -eq 1 -and $listen[0].OwningProcess -eq $GatewayPid) {
                return $now
            }
        } catch {}
        Start-Sleep -Milliseconds 300
    }
    throw 'The restarted gateway process did not reach expected healthy state on 127.0.0.1:4196.'
}

try {
    Stop-Process -Id $oldProc.Id
    $stopped = $true
    if (-not $oldProc.WaitForExit(10000)) {
        throw 'Predecessor process did not exit cleanly within 10s.'
    }
    [IO.File]::Replace($stage, $expected, $backup)
    $swapped = $true
    $replacement = Start-Gateway $hybridArgs
    $postHealth = Wait-Gateway $replacement.Id $true

    # Verify public OAuth metadata & anonymous denial
    $legacy = Invoke-RestMethod -Uri "$origin/.well-known/oauth-protected-resource/mcp/v1" -TimeoutSec 8
    $library = Invoke-RestMethod -Uri "$origin/.well-known/oauth-protected-resource/mcp/library/v1" -TimeoutSec 8
    if ($legacy.resource -cne "$origin/mcp/v1" -or $library.resource -cne "$origin/mcp/library/v1") {
        throw 'Unexpected public protected-resource metadata after activation.'
    }
    $probeStatus = 0
    $probeChallenge = ''
    try {
        $probe = Invoke-WebRequest -UseBasicParsing -Uri "$origin/mcp/library/v1" -Method Post -Body '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' -ContentType 'application/json' -TimeoutSec 8
        $probeStatus = [int]$probe.StatusCode
    } catch {
        $probeResponse = $_.Exception.Response
        if ($null -eq $probeResponse) { throw }
        $probeStatus = [int]$probeResponse.StatusCode
        if ($probeResponse.Headers -is [Net.WebHeaderCollection]) {
            $probeChallenge = $probeResponse.Headers['WWW-Authenticate']
        } else {
            $probeChallenge = $probeResponse.Headers.WwwAuthenticate -join ','
        }
    }
    if ($probeStatus -ne 401 -or $probeChallenge -notlike '*/oauth-protected-resource/mcp/library/v1*') {
        throw 'Public library route did not enforce bearer OAuth challenge after activation.'
    }

    [ordered]@{
        status = 'PERMANENT_HYBRID_ENDPOINT_ACTIVATED'
        pid = $replacement.Id
        binary_sha256 = $newHash.ToLowerInvariant()
        previous_sha256 = $oldHash.ToLowerInvariant()
        backup_binary = $backup
        health_post_activation = $postHealth
        public_anonymous_status = $probeStatus
    } | ConvertTo-Json -Depth 6
} catch {
    $problem = $_
    if ($replacement -and -not $replacement.HasExited) {
        Stop-Process -Id $replacement.Id -ErrorAction SilentlyContinue
        $null = $replacement.WaitForExit(10000)
    }
    if ($swapped) {
        $restore = "$expected.rollback-stage-$([Guid]::NewGuid().ToString('n'))"
        Copy-Item -LiteralPath $backup -Destination $restore
        [IO.File]::Replace($restore, $expected, "$backup.failed-candidate")
        if ((Get-FileHash -LiteralPath $expected -Algorithm SHA256).Hash -cne $oldHash) {
            throw 'Restored gateway hash differs from predecessor.'
        }
    }
    if ($stopped -and $oldProc.HasExited) {
        $restored = Start-Gateway $baseArgs
        $null = Wait-Gateway $restored.Id $false
        Write-Output 'PREDECESSOR_RESTORED'
    }
    throw $problem
}
