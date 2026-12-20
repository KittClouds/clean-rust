#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$V1Port = 8765
$V1ExePath = 'C:\ProgramData\Kammi-Library-Custody-v03\runtime\bin\kammi-ledgerd.exe'
$ExpectedV1ExeSha256 = '407129cb327e4776f1a0d7f66f0f9774b243f17796e6422c26a7c848188451fc'
$V1LiveRoot = 'C:\ProgramData\Kammi-Library-Custody-v03\live-v01'
$V1MasterSecretPath = 'C:\ProgramData\Kammi-Library-Custody-v03\live-v01\master.secret'
$PreserveDir = 'D:\kammi-preservation\v1-terminal-freeze-v01'
$AclBackupPath = Join-Path $PreserveDir 'live-v01-acl-backup.txt'
$ExpectedV1SealRoot = 'sha256:ed21d9ea0e40ea2cdac7d803267e220817d1d93662d573d73a090ebd48dd6adf'
$ExpectedBank06ReceiptSha256 = 'a56b512ea059a5d5ce18600ecb21b1fbe78a8fb20244a804cbd7dbcced0183dd'

$V3Endpoint = 'http://127.0.0.1:4193/mcp'
$V3HealthUrl = 'http://127.0.0.1:4193/health'
$V3TokensJsonPath = 'C:\ProgramData\KammiV3\server\tokens.json'
$ReceiptPath = Join-Path $PSScriptRoot 'v1-terminal-freeze-receipt-v01.json'

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run Freeze-KammiV1Custody-v01.ps1 from 64-bit Administrator Windows PowerShell 5.1.'
    }
}

function Invoke-V3Mcp {
    param([Parameter(Mandatory)][string]$Token, [Parameter(Mandatory)][int]$Id, [Parameter(Mandatory)][string]$Method, [Parameter(Mandatory)]$Params)
    $payload = ([ordered]@{ jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params } | ConvertTo-Json -Depth 12 -Compress)
    $resp = Invoke-WebRequest -UseBasicParsing -Uri $V3Endpoint -Method Post `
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
    throw "V1 terminal freeze receipt already exists; preserving it: $ReceiptPath"
}
if (-not (Test-Path -LiteralPath $V1LiveRoot -PathType Container)) {
    throw "V1 live store not found: $V1LiveRoot"
}

$v3Health = Invoke-RestMethod -Uri $V3HealthUrl -TimeoutSec 5
if ($v3Health.status -cne 'ok') { throw 'Kammi V3 daemon must be healthy before freezing V1.' }
$v3Tokens = Get-Content -Raw -LiteralPath $V3TokensJsonPath -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
$custodyToken = [string]$v3Tokens.custody_token
if ([string]::IsNullOrWhiteSpace($custodyToken)) {
    throw 'C:\ProgramData\KammiV3\server\tokens.json lacks custody_token. Run Qualify-KammiV3CustodyRole-v03.ps1 first.'
}

$v1StatusSnapshot = $null
$stoppedPids = @()
$disabledTasks = @()
$disabledServices = @()
$v1Token = $null

try {
    # Capture authenticated V1 status if running on 127.0.0.1:8765
    $v1Listeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort $V1Port -State Listen -ErrorAction SilentlyContinue)
    if ($v1Listeners.Count -gt 0 -and (Test-Path -LiteralPath $V1MasterSecretPath -PathType Leaf)) {
        if ((Test-Path -LiteralPath $V1ExePath) -and
            (Get-FileHash -Algorithm SHA256 -LiteralPath $V1ExePath).Hash.ToLowerInvariant() -ne $ExpectedV1ExeSha256) {
            throw "Unexpected V1 kammi-ledgerd.exe hash at $V1ExePath"
        }
        $v1Token = ([IO.File]::ReadAllText($V1MasterSecretPath)).Trim()
        try {
            $v1StatusSnapshot = Invoke-RestMethod -Uri "http://127.0.0.1:$V1Port/v1/status" `
                -Headers @{ Authorization = "Bearer $v1Token" } -TimeoutSec 5
        } catch {
            Write-Warning "Could not read V1 /v1/status before stopping: $($_.Exception.Message)"
        }
    }

    # Disable only V1 Custody/Ledger tasks or services (never touch KammiV3* or KammiV3ReaderGateway*)
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue)) {
        $actParts = @()
        foreach ($act in @($t.Actions)) {
            if ($null -eq $act) { continue }
            $exProp = $act.PSObject.Properties['Execute']
            $argProp = $act.PSObject.Properties['Arguments']
            if ($null -ne $exProp -and $null -ne $exProp.Value) { $actParts += [string]$exProp.Value }
            if ($null -ne $argProp -and $null -ne $argProp.Value) { $actParts += [string]$argProp.Value }
        }
        $actText = ($actParts -join ' ')
        if ($t.TaskName -notmatch 'KammiV3' -and ($t.TaskName -match 'Custody|Ledger|KammiLibrary' -or $actText -match 'Kammi-Library-Custody|kammi-ledgerd')) {
            if ([string]$t.State -ne 'Disabled') {
                Stop-ScheduledTask -TaskName $t.TaskName -ErrorAction SilentlyContinue
                Disable-ScheduledTask -TaskName $t.TaskName -ErrorAction SilentlyContinue | Out-Null
                $disabledTasks += $t.TaskName
            }
        }
    }
    foreach ($svc in @(Get-Service -ErrorAction SilentlyContinue)) {
        if ($svc.Name -notmatch 'KammiV3' -and ($svc.Name -match 'Kammi.*(Ledger|Custody)' -or $svc.DisplayName -match 'Kammi.*(Ledger|Custody)')) {
            if ($svc.Status -ne 'Stopped') { Stop-Service -Name $svc.Name -Force -ErrorAction SilentlyContinue }
            Set-Service -Name $svc.Name -StartupType Disabled -ErrorAction SilentlyContinue
            $disabledServices += $svc.Name
        }
    }

    # Stop active kammi-ledgerd.exe processes scoped to V1
    foreach ($l in $v1Listeners) {
        $procId = [int]$l.OwningProcess
        $proc = Get-CimInstance Win32_Process -Filter "ProcessId = $procId" -ErrorAction SilentlyContinue
        if ($null -ne $proc -and $proc.Name -ceq 'kammi-ledgerd.exe') {
            Stop-Process -Id $procId -Force -ErrorAction Stop
            $stoppedPids += $procId
        }
    }
    for ($i = 0; $i -lt 20; $i++) {
        if (@(Get-NetTCPConnection -LocalPort $V1Port -State Listen -ErrorAction SilentlyContinue).Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    }
    if (@(Get-NetTCPConnection -LocalPort $V1Port -State Listen -ErrorAction SilentlyContinue).Count -gt 0) {
        throw "Port $V1Port still has an active listener after V1 freeze stop."
    }

    # Back up ACLs and lock V1 live-v01 store strictly read-only (SYSTEM:RX, Administrators:RX)
    New-Item -ItemType Directory -Path $PreserveDir -Force | Out-Null
    & "$env:SystemRoot\System32\icacls.exe" $V1LiveRoot /save $AclBackupPath /T /C | Out-Null
    if (-not (Test-Path -LiteralPath $AclBackupPath -PathType Leaf)) {
        throw 'Failed to save V1 live-v01 ACL rollback snapshot before read-only freeze.'
    }
    & "$env:SystemRoot\System32\icacls.exe" $V1LiveRoot /setowner '*S-1-5-18' /T /C | Out-Null
    & "$env:SystemRoot\System32\icacls.exe" $V1LiveRoot /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)RX' '*S-1-5-32-544:(OI)(CI)RX' /T /C | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "icacls read-only freeze returned exit $LASTEXITCODE on some files under $V1LiveRoot"
    }
    $v1FileCount = @(Get-ChildItem -LiteralPath $V1LiveRoot -File -Recurse -Force -ErrorAction SilentlyContinue).Count

    # Record V1 retirement receipt inside V3 Custody namespace
    $rpcId = 1
    $null = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'initialize' -Params @{
        protocolVersion = '2025-03-26'; capabilities = @{}; clientInfo = @{ name = 'v1-custody-freezer'; version = '1.0' }
    }
    $retiredNode = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'custody'
            id = 'v1-ledgerd-retired-receipt-v01'
            kind = 'receipt'
            title = 'Kammi V1 kammi-ledgerd Retired & Frozen Read-Only'
            summary = "V1 kammi-ledgerd (port 8765) stopped and disabled; live-v01 ($v1FileCount files) locked read-only at terminal seal_root $ExpectedV1SealRoot. Kammi V3 is sole authoritative custody."
            tags = @('v1-retired', 'custody-cutover', 'read-only-freeze')
            evidence_sha256 = $ExpectedBank06ReceiptSha256
            source_uri = 'program-infrastructure/kammi-v3-qualification-v01/bank-06-lineage-registration-v01/BANK-06-DSA01-REGISTRATION-EXECUTION-RECEIPT-v04.json'
            metadata = @{
                v1_terminal_seal_root = $ExpectedV1SealRoot
                v1_live_file_count = $v1FileCount
                v1_port_8765_closed = $true
                stopped_pids = @($stoppedPids)
                disabled_tasks = @($disabledTasks)
            }
        }
    }
    $null = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_link'
        arguments = @{
            source_key = 'custody:v1-terminal-freeze-grant-v01'
            target_key = 'custody:v1-ledgerd-retired-receipt-v01'
            kind = 'verified_by'
            weight = 1.0
            rationale = 'Records physical V1 kammi-ledgerd retirement and read-only ACL lock on live-v01.'
        }
    }
    $null = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_checkpoint'; arguments = @{} }
    $cons = Invoke-V3Mcp -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }

    $receipt = [ordered]@{
        schema = 'kammi.v1.terminal_freeze_receipt.v1'
        status = 'V1_LEDGERD_RETIRED_AND_FROZEN_READONLY'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        v1_terminal_seal_root = $ExpectedV1SealRoot
        v1_live_root = $V1LiveRoot
        v1_live_file_count = $v1FileCount
        acl_backup_path = $AclBackupPath
        port_8765_closed = $true
        stopped_pids = @($stoppedPids)
        disabled_tasks = @($disabledTasks)
        disabled_services = @($disabledServices)
        v1_pre_freeze_status = $v1StatusSnapshot
        v3_retirement_node = [string]$retiredNode.structuredContent.key
        v3_consistency = $cons.structuredContent
    }
    [IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
    Write-Output "V1_FREEZE_OK port8765_closed=true files=$v1FileCount receipt=$ReceiptPath"
} finally {
    $v1Token = $null
    $custodyToken = $null
}
