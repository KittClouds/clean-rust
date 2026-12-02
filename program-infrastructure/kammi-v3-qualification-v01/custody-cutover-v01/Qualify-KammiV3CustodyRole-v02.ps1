#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$EndpointUrl = 'http://127.0.0.1:4193/mcp'
$HealthUrl = 'http://127.0.0.1:4193/health'
$TaskName = 'KammiV3LocalGraphDaemon'
$WorkerAccount = 'DESKTOP-N8K3I16\KammiV3Worker'
$WorkerSid = 'S-1-5-21-1437352242-3184704396-2143392977-1013'
$ExpectedDaemonPath = 'C:\Program Files\KammiV3\bin\kammid.exe'
$ExpectedDaemonSha256 = '15cd08a20761ab1de9e365103c23a964ef4a1e416de5e9d19d7f09b652f90554'
$ExpectedReaderTokenSha256 = '750bbad93518745518f29733399075f842f3c6e4b24cc5f41f1a0314305e2b98'
$ExpectedWorkerTokenSha256 = '13e5666062cb4dea1e0dd8a76e4b47c9d255f8695a457f55457c4d8191059a05'
$ProtectedTokenFile = 'C:\ProgramData\KammiV3\server\tokens.json'
$ProtectedLauncher = 'C:\ProgramData\KammiV3\Run-KammiV3.ps1'
$V1ArchiveReceiptPath = 'C:\code land\clean-rust\program-infrastructure\kammi-v3-qualification-v01\bank-06-lineage-registration-v01\BANK-06-DSA01-REGISTRATION-EXECUTION-RECEIPT-v04.json'
$ExpectedBank06ReceiptSha256 = 'a56b512ea059a5d5ce18600ecb21b1fbe78a8fb20244a804cbd7dbcced0183dd'
$ExpectedV1SealRoot = 'sha256:ed21d9ea0e40ea2cdac7d803267e220817d1d93662d573d73a090ebd48dd6adf'
$V1LiveRoot = 'C:\ProgramData\Kammi-Library-Custody-v03\live-v01'
$ReceiptPath = Join-Path $PSScriptRoot 'v3-custody-qualification-receipt-v01.json'

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this script from 64-bit Administrator Windows PowerShell 5.1.'
    }
}

function Get-Sha256Hex {
    param([Parameter(Mandatory)][string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function New-RandomToken {
    $raw = [byte[]]::new(32)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($raw) } finally { $rng.Dispose() }
    try {
        return [Convert]::ToBase64String($raw).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    } finally {
        [Array]::Clear($raw, 0, $raw.Length)
    }
}

function Get-Prop {
    param($Obj, [Parameter(Mandatory)][string]$Name)
    if ($null -eq $Obj) { return $null }
    $prop = $Obj.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $null }
    return $prop.Value
}

function Invoke-V3McpRaw {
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
    $code = 0; $content = ''
    try {
        $resp = Invoke-WebRequest -UseBasicParsing -Uri $EndpointUrl -Method Post `
            -ContentType 'application/json' `
            -Headers @{ Accept = 'application/json, text/event-stream'; Authorization = "Bearer $Token" } `
            -Body $payload -TimeoutSec 10
        $code = [int]$resp.StatusCode; $content = [string]$resp.Content
    } catch {
        if ($null -eq $_.Exception.Response) { throw }
        $code = [int]$_.Exception.Response.StatusCode
        $reader = [IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
        try { $content = $reader.ReadToEnd() } finally { $reader.Dispose() }
    }
    $json = if ($content) { $content | ConvertFrom-Json -ErrorAction Stop } else { $null }
    return [pscustomobject]@{ StatusCode = $code; Json = $json; Raw = $content }
}

function Update-LauncherWithCustody {
    param([Parameter(Mandatory)][string]$LauncherPath)

    $text = Get-Content -Raw -LiteralPath $LauncherPath -ErrorAction Stop
    # If an earlier run inserted a broken or partial edit, start clean from .before-custody-v01 if needed.
    $lines = @($text -split "\r?\n")
    $outLines = New-Object System.Collections.Generic.List[string]
    $hasCustodyAssign = $false
    $inserted = $false

    foreach ($line in $lines) {
        if ($line -match '(?i)Remove-Item\s+Env:KAMMI_V3_CUSTODY_TOKEN' -or
            $line -match '(?i)\$env:KAMMI_V3_CUSTODY_TOKEN\s*=\s*(\$null|[''"]{2})\s*$' -or
            $line -match '(?i)SetEnvironmentVariable\(\s*[''"]KAMMI_V3_CUSTODY_TOKEN[''"]\s*,\s*(\$null|[''"]{2})') {
            continue
        }
        if ($line -match '(?i)KAMMI_V3_CUSTODY_TOKEN' -and $line -notmatch '(?i)(\$null|[''"]{2})\s*$') {
            $hasCustodyAssign = $true
        }
        $outLines.Add($line) | Out-Null

        if (-not $inserted -and -not $hasCustodyAssign) {
            if ($line -match '^(\s*)\$env:KAMMI_V3_WORKER_TOKEN\s*=\s*(.+)$') {
                $indent = $Matches[1]
                $expr = $Matches[2]
                $custExpr = $expr -replace '(?i)worker', 'custody'
                if ($custExpr -cne $expr) {
                    $outLines.Add("${indent}`$env:KAMMI_V3_CUSTODY_TOKEN = $custExpr") | Out-Null
                    $hasCustodyAssign = $true
                    $inserted = $true
                }
            } elseif ($line -match '^(\s*)(.*\[(?:System\.)?Environment\]::SetEnvironmentVariable\(\s*[''"])KAMMI_V3_WORKER_TOKEN([''"]\s*,\s*)(.+)$') {
                $indent = $Matches[1]
                $prefix = $Matches[2]
                $mid = $Matches[3]
                $rest = $Matches[4] -replace '(?i)worker', 'custody'
                if ($rest -cne $Matches[4]) {
                    $outLines.Add("${indent}${prefix}KAMMI_V3_CUSTODY_TOKEN${mid}${rest}") | Out-Null
                    $hasCustodyAssign = $true
                    $inserted = $true
                }
            } elseif ($line -match '^(\s*)(.*Environment(?:Variables)?\[[''"])KAMMI_V3_WORKER_TOKEN([''"]\]\s*=\s*)(.+)$') {
                $indent = $Matches[1]
                $prefix = $Matches[2]
                $mid = $Matches[3]
                $rest = $Matches[4] -replace '(?i)worker', 'custody'
                if ($rest -cne $Matches[4]) {
                    $outLines.Add("${indent}${prefix}KAMMI_V3_CUSTODY_TOKEN${mid}${rest}") | Out-Null
                    $hasCustodyAssign = $true
                    $inserted = $true
                }
            } elseif ($line -match '^(\s*).*--worker-token\s+') {
                # Handle CLI argument passing if launcher constructs args array/list directly
                $indent = $Matches[1]
                $custLine = $line -replace '--worker-token', '--custody-token' -replace '(?i)worker', 'custody'
                if ($custLine -cne $line) {
                    $outLines.Add($custLine) | Out-Null
                    $hasCustodyAssign = $true
                    $inserted = $true
                }
            }
        }
    }

    if (-not $hasCustodyAssign) {
        $interesting = @($lines | Where-Object { $_ -match '(?i)KAMMI_V3|token|kammid|Start-Process|ProcessStartInfo' })
        throw ("Could not safely wire KAMMI_V3_CUSTODY_TOKEN in Run-KammiV3.ps1. Matching lines:`n" + ($interesting -join "`n"))
    }

    $newText = ($outLines -join "`r`n")
    if ($text.EndsWith("`n") -and -not $newText.EndsWith("`n")) {
        $newText += "`r`n"
    }

    $parseErrors = $null; $tokens = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($newText, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        $msgs = ($parseErrors | ForEach-Object { $_.Message }) -join '; '
        throw "Refusing to write syntactically invalid Run-KammiV3.ps1: $msgs"
    }

    if ($newText -cne $text) {
        $backup = "$LauncherPath.before-custody-v02"
        if (-not (Test-Path -LiteralPath $backup)) {
            Copy-Item -LiteralPath $LauncherPath -Destination $backup -ErrorAction Stop
        }
        [IO.File]::WriteAllText($LauncherPath, $newText, [Text.UTF8Encoding]::new($false))
        return $true
    }
    return $false
}

Assert-Administrator
if (Test-Path -LiteralPath $ReceiptPath -PathType Leaf) {
    throw "Receipt already exists; preserving it: $ReceiptPath"
}
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $ExpectedDaemonPath).Hash.ToLowerInvariant() -cne $ExpectedDaemonSha256) {
    throw 'Installed kammid.exe hash mismatch.'
}
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $V1ArchiveReceiptPath).Hash.ToLowerInvariant() -cne $ExpectedBank06ReceiptSha256) {
    throw 'BANK-06 V1 terminal receipt hash mismatch.'
}
if (-not (Test-Path -LiteralPath $ProtectedTokenFile -PathType Leaf) -or -not (Test-Path -LiteralPath $ProtectedLauncher -PathType Leaf)) {
    throw 'Protected KammiV3 server token store or launcher missing.'
}

$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
$taskSid = ([Security.Principal.NTAccount]::new($task.Principal.UserId)).Translate([Security.Principal.SecurityIdentifier]).Value
if ($taskSid -cne $WorkerSid) {
    throw "Unexpected KammiV3LocalGraphDaemon principal SID: $taskSid"
}

$tokens = Get-Content -Raw -LiteralPath $ProtectedTokenFile -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
$readerToken = $null
$workerToken = $null
$custodyToken = $null

foreach ($prop in $tokens.PSObject.Properties) {
    $val = [string]$prop.Value
    if ([string]::IsNullOrEmpty($val)) { continue }
    $h = Get-Sha256Hex -Text $val
    if ($h -ceq $ExpectedReaderTokenSha256) { $readerToken = $val }
    elseif ($h -ceq $ExpectedWorkerTokenSha256) { $workerToken = $val }
    elseif ($prop.Name -ceq 'custody') { $custodyToken = $val }
}
if ([string]::IsNullOrEmpty($readerToken) -or [string]::IsNullOrEmpty($workerToken)) {
    throw 'Could not locate expected Reader and Worker tokens inside protected tokens.json.'
}

$custodyCreated = $false
if ([string]::IsNullOrEmpty($custodyToken)) {
    $custodyToken = New-RandomToken
    $custodyCreated = $true
    $backupTokens = "$ProtectedTokenFile.before-custody-v02"
    if (-not (Test-Path -LiteralPath $backupTokens)) {
        Copy-Item -LiteralPath $ProtectedTokenFile -Destination $backupTokens -ErrorAction Stop
    }
    $updatedTokens = [ordered]@{}
    foreach ($prop in $tokens.PSObject.Properties) { $updatedTokens[$prop.Name] = $prop.Value }
    $updatedTokens['custody'] = $custodyToken
    [IO.File]::WriteAllText($ProtectedTokenFile, ($updatedTokens | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
    & "$env:SystemRoot\System32\icacls.exe" $ProtectedTokenFile /inheritance:r /grant:r "*S-1-5-18:F" "*S-1-5-32-544:F" "*$($WorkerSid):R" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls failed for $ProtectedTokenFile" }
}
$custodyHash = Get-Sha256Hex -Text $custodyToken

$launcherUpdated = Update-LauncherWithCustody -LauncherPath $ProtectedLauncher

try {
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    $oldListeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue)
    foreach ($l in $oldListeners) {
        Stop-Process -Id ([int]$l.OwningProcess) -Force -ErrorAction SilentlyContinue
    }
    for ($w = 0; $w -lt 20; $w++) {
        if (@(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue).Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    }
    Start-ScheduledTask -TaskName $TaskName -ErrorAction Stop

    $health = $null
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 250
        try { $health = Invoke-RestMethod -Uri $HealthUrl -TimeoutSec 2; break } catch {}
    }
    if ($null -eq $health -or $health.status -cne 'ok') {
        throw 'Kammi V3 daemon failed to recover on 127.0.0.1:4193 after restart.'
    }

    $newListeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction Stop)
    if ($newListeners.Count -ne 1) { throw 'Expected exactly one loopback listener on 127.0.0.1:4193.' }
    $daemonPid = [int]$newListeners[0].OwningProcess
    $procInfo = Get-CimInstance Win32_Process -Filter "ProcessId = $daemonPid" -ErrorAction Stop
    $procOwner = (Invoke-CimMethod -InputObject $procInfo -MethodName GetOwnerSid -ErrorAction Stop).Sid
    if ($procOwner -cne $WorkerSid) { throw "Daemon owner mismatch after restart: $procOwner" }
    if ($procInfo.CommandLine.Contains($custodyToken) -or $procInfo.CommandLine.Contains($workerToken) -or $procInfo.CommandLine.Contains($readerToken)) {
        throw 'Token leaked in daemon command line!'
    }

    $rpcId = 1
    $readerList = Invoke-V3McpRaw -Token $readerToken -Id ($rpcId++) -Method 'tools/list' -Params @{}
    if ($readerList.StatusCode -ne 200 -or $null -eq (Get-Prop $readerList.Json 'result')) {
        throw "Reader tools/list failed HTTP $($readerList.StatusCode): $($readerList.Raw)"
    }
    $readerPromote = Invoke-V3McpRaw -Token $readerToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'custody_promote_claim'; arguments = @{ key = 'research:v1-custody-terminal-anchor-bank06-v04'; authority_status = 'verified'; evidence_sha256 = $ExpectedBank06ReceiptSha256 }
    }

    $workerList = Invoke-V3McpRaw -Token $workerToken -Id ($rpcId++) -Method 'tools/list' -Params @{}
    if ($workerList.StatusCode -ne 200 -or $null -eq (Get-Prop $workerList.Json 'result')) {
        throw "Worker tools/list failed HTTP $($workerList.StatusCode): $($workerList.Raw)"
    }
    $workerPromote = Invoke-V3McpRaw -Token $workerToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'custody_promote_claim'; arguments = @{ key = 'research:v1-custody-terminal-anchor-bank06-v04'; authority_status = 'verified'; evidence_sha256 = $ExpectedBank06ReceiptSha256 }
    }
    $workerCustodyWrite = Invoke-V3McpRaw -Token $workerToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'; arguments = @{ namespace = 'custody'; id = 'probe-denied'; kind = 'grant'; title = 'denied'; summary = 'denied'; evidence_sha256 = $ExpectedBank06ReceiptSha256 }
    }

    $custodyList = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/list' -Params @{}
    $custodyResult = Get-Prop $custodyList.Json 'result'
    if ($custodyList.StatusCode -ne 200 -or $null -eq $custodyResult) {
        $launcherLines = @((Get-Content -LiteralPath $ProtectedLauncher) | Where-Object { $_ -match '(?i)KAMMI_V3|token|kammid|Start-Process|ProcessStartInfo' })
        throw ("Custody tools/list failed HTTP $($custodyList.StatusCode): $($custodyList.Raw)`nLauncher summary:`n" + ($launcherLines -join "`n"))
    }
    $custodyToolNames = @($custodyResult.tools | ForEach-Object { [string]$_.name })

    $custodyGrant = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'custody'
            id = 'v1-terminal-freeze-grant-v01'
            kind = 'grant'
            title = 'V1 Custody Terminal Freeze Grant (BANK-06 v04 Anchor)'
            summary = "Designates V1 seal_root $ExpectedV1SealRoot (BANK-06 v04) as V1 final freeze anchor while V3 serves authoritative custody."
            tags = @('v1-freeze', 'custody-cutover', 'lane0a')
            evidence_sha256 = $ExpectedBank06ReceiptSha256
            source_uri = 'program-infrastructure/kammi-v3-qualification-v01/bank-06-lineage-registration-v01/BANK-06-DSA01-REGISTRATION-EXECUTION-RECEIPT-v04.json'
            metadata = @{ v1_seal_root = $ExpectedV1SealRoot; custodian_role = 'Custody' }
        }
    }
    $grantRes = Get-Prop $custodyGrant.Json 'result'

    $anchorNode = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_get_node'; arguments = @{ key = 'research:v1-custody-terminal-anchor-bank06-v04' }
    }
    $anchorRes = Get-Prop $anchorNode.Json 'result'
    $promotedAnchor = $false
    if ($null -ne $anchorRes -and -not [bool](Get-Prop $anchorRes 'isError')) {
        $promo = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
            name = 'custody_promote_claim'
            arguments = @{
                key = 'research:v1-custody-terminal-anchor-bank06-v04'
                authority_status = 'verified'
                evidence_sha256 = $ExpectedBank06ReceiptSha256
                supporting_receipt_key = 'custody:v1-terminal-freeze-grant-v01'
            }
        }
        $promoRes = Get-Prop $promo.Json 'result'
        if ($null -ne $promoRes -and -not [bool](Get-Prop $promoRes 'isError')) {
            $promotedAnchor = ([string]$promoRes.structuredContent.authority_status -ceq 'verified')
        }
    }

    $ckpt = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_checkpoint'; arguments = @{} }
    $cons = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }
    $consSc = (Get-Prop $cons.Json 'result').structuredContent

    $v1ArchivePresent = (Test-Path -LiteralPath $V1LiveRoot -PathType Container)
    $v1FileCount = if ($v1ArchivePresent) { @(Get-ChildItem -LiteralPath $V1LiveRoot -File -Recurse -ErrorAction SilentlyContinue).Count } else { 0 }

    $readerErr = Get-Prop $readerPromote.Json 'error'
    $workerErr = Get-Prop $workerPromote.Json 'error'
    $workerWriteErr = Get-Prop $workerCustodyWrite.Json 'error'
    $workerWriteRes = Get-Prop $workerCustodyWrite.Json 'result'

    $checks = [ordered]@{
        daemon_restarted_under_worker_sid = ($procOwner -ceq $WorkerSid)
        reader_tools_count_11 = (@($readerList.Json.result.tools).Count -eq 11)
        reader_custody_promote_denied = ($null -ne $readerErr -and $readerErr.code -eq -32003)
        worker_tools_count_17 = (@($workerList.Json.result.tools).Count -eq 17)
        worker_custody_promote_denied = ($null -ne $workerErr -and $workerErr.code -eq -32003)
        worker_custody_namespace_denied = ($null -ne $workerWriteErr -or ($null -ne $workerWriteRes -and [bool](Get-Prop $workerWriteRes 'isError')))
        custody_tools_count_18 = ($custodyToolNames.Count -eq 18 -and 'custody_promote_claim' -in $custodyToolNames)
        custody_grant_created = ($custodyGrant.StatusCode -eq 200 -and $null -ne $grantRes -and -not [bool](Get-Prop $grantRes 'isError') -and [string]$grantRes.structuredContent.key -ceq 'custody:v1-terminal-freeze-grant-v01')
        anchor_promoted_verified = $promotedAnchor
        graph_consistent = ([bool]$consSc.consistent)
    }
    $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
    $receipt = [ordered]@{
        schema = 'kammi.v3.custody_role_qualification_receipt.v1'
        status = if ($failed.Count -eq 0) { 'KAMMI_V3_CUSTODY_ROLE_QUALIFIED' } else { 'KAMMI_V3_CUSTODY_ROLE_QUALIFICATION_FAILED' }
        observed_utc = [DateTime]::UtcNow.ToString('o')
        task_name = $TaskName
        worker_account = $WorkerAccount
        worker_sid = $WorkerSid
        daemon_pid = $daemonPid
        daemon_sha256 = $ExpectedDaemonSha256
        custody_token_created = $custodyCreated
        custody_token_sha256 = $custodyHash
        launcher_updated = $launcherUpdated
        anchor_promoted_to_verified = $promotedAnchor
        v1_archive_parity = [ordered]@{
            v1_terminal_seal_root = $ExpectedV1SealRoot
            v1_live_root_present = $v1ArchivePresent
            v1_live_file_count = $v1FileCount
            note = 'V1 kammi-ledgerd remains frozen read-only custody blob archive; V3 holds authoritative custody grants and graph lineage.'
        }
        checks = $checks
        failed_checks = $failed
        consistency = $consSc
        raw_tokens_recorded = $false
    }
    [IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
    Write-Output "CUSTODY_STATUS=$($receipt.status) receipt=$ReceiptPath"
    if ($failed.Count -gt 0) { exit 1 }
} finally {
    $readerToken = $null
    $workerToken = $null
    $custodyToken = $null
}
