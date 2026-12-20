#Requires -Version 5.1
<#
.SYNOPSIS
Prepares or installs the qualified Kammi Live Library gateway as a Windows service.

.DESCRIPTION
V02 supports both a verified live predecessor and a stopped gateway with its original
scheduled task available for rollback. -CheckOnly is read-only and does not require elevation.
The mutating path requires elevation and the service-account password dialog.
#>
[CmdletBinding()]
param(
    [switch] $CheckOnly,
    [switch] $AllowOfflinePredecessor,
    [string] $CandidateExe = 'D:\cargo-targets\kammi-live-library-v01\release\kammi-link-gateway.exe',
    [Parameter(Mandatory = $true)][string] $ExpectedCandidateSha256,
    [string] $ServiceName = 'KammiLinkGatewayV01',
    [string] $ServiceAccount = "$env:USERDOMAIN\$env:USERNAME",
    [string] $PublicOrigin = 'https://kammi-link.kittcloudworx.dpdns.org',
    [string] $DataDir = (Join-Path $env:LOCALAPPDATA 'KammiLinkV01'),
    [string] $HybridStoreDir = (Join-Path $env:LOCALAPPDATA 'KammiHybridRuntime\fob01-operational'),
    [string] $BootstrapGeneration = (Join-Path $env:LOCALAPPDATA 'KammiHybridRuntime\fob01-p4\generations\gen-0004-p4-c2'),
    [string] $ModelDir = 'D:\phoenix-models\embeddinggemma-300m-ONNX',
    [string] $V3TokenFile = (Join-Path $env:LOCALAPPDATA 'KammiV3\worker.token'),
    [switch] $SkipPublicProbe
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$bind = '127.0.0.1:4196'
$health = 'http://127.0.0.1:4196/health'
$taskName = 'KammiLinkGatewayV01'
$receiptDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'receipts'

function Get-Sha([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-TaskXmlSha([string]$Xml) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($Xml)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

# Read-only preflight.
if (-not (Test-Path -LiteralPath $CandidateExe -PathType Leaf)) { throw "Candidate missing: $CandidateExe" }
$candSha = Get-Sha $CandidateExe
if ($candSha -cne $ExpectedCandidateSha256.ToLowerInvariant()) { throw "Candidate hash $candSha does not match the qualified hash." }
foreach ($p in @($HybridStoreDir, $ModelDir)) {
    if (-not (Test-Path -LiteralPath $p -PathType Container)) { throw "Missing directory: $p" }
}
if (-not (Test-Path -LiteralPath (Join-Path $HybridStoreDir 'CURRENT.json') -PathType Leaf)) { throw 'Operational hybrid store has no CURRENT.json' }
if (-not (Test-Path -LiteralPath $V3TokenFile -PathType Leaf)) { throw "V3 Worker token file not present (the file is not read): $V3TokenFile" }
if (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue) { throw "Service '$ServiceName' already exists; use the V02 rollback script before reinstalling." }

# The default service account must be the same Windows user whose model, token and data files
# passed preflight. This prevents a successful SCM registration that cannot read user files.
$currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$serviceSid = ([Security.Principal.NTAccount]::new($ServiceAccount)).Translate([Security.Principal.SecurityIdentifier]).Value
if ($serviceSid -ne $currentSid) {
    throw "ServiceAccount must resolve to the current Windows user; this package uses that user's protected model, data and V3 token paths."
}

$before = $null
$listeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)
if ($listeners.Count -gt 1) { throw 'Expected zero or one listener on 127.0.0.1:4196.' }
$mode = 'live_predecessor'
$oldPid = $null
$oldExe = $null
$oldArgs = $null
$oldSha = $null
$task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
$taskXml = $null
$taskXmlSha = $null
$taskEnabled = $false
$taskAction = $null
if ($task) {
    $taskXml = Export-ScheduledTask -TaskName $taskName
    $taskXmlSha = Get-TaskXmlSha $taskXml
    $taskEnabled = [bool]$task.Settings.Enabled
    if (@($task.Actions).Count -ne 1) { throw "Scheduled task '$taskName' is not the expected single-action task." }
    $taskAction = $task.Actions[0]
}

if ($listeners.Count -eq 1) {
    try { $before = Invoke-RestMethod -Uri $health -TimeoutSec 5 }
    catch { throw "Listener exists on 4196 but health failed; refusing cutover: $($_.Exception.Message)" }
    if ($before.status -cne 'ok' -or $before.library_enabled -ne $true) { throw 'Live gateway is not healthy; refusing cutover.' }
    $oldPid = [int]$listeners[0].OwningProcess
    $oldCim = Get-CimInstance Win32_Process -Filter "ProcessId=$oldPid"
    $oldExe = $oldCim.ExecutablePath
    $oldCmd = $oldCim.CommandLine
    if ([IO.Path]::GetFileName($oldExe) -cne 'kammi-link-gateway.exe') { throw "Listener on 4196 is not the expected gateway executable: $oldExe" }
    $oldArgs = $oldCmd.Substring($oldCmd.IndexOf('.exe', [StringComparison]::OrdinalIgnoreCase) + 4).Trim().TrimStart('"').Trim()
    $oldSha = Get-Sha $oldExe
} else {
    if (-not $AllowOfflinePredecessor) {
        throw "No listener exists on 4196. The service is not installed. Re-run with -AllowOfflinePredecessor to use the captured scheduled task as rollback."
    }
    if (-not $task) { throw "Offline cutover requires the existing '$taskName' scheduled task so rollback can restore the previous start route." }
    if ([IO.Path]::GetFileName([string]$taskAction.Execute) -notin @('powershell.exe', 'pwsh.exe')) {
        throw "Offline rollback task has an unexpected executable: $($taskAction.Execute)"
    }
    $taskArgs = [string]$taskAction.Arguments
    $runnerMatch = [regex]::Match($taskArgs, '(?i)-File\s+"([^"]+Run-KammiLinkGatewayDaemon-v01\.ps1)"')
    if (-not $runnerMatch.Success) {
        $runnerMatch = [regex]::Match($taskArgs, '(?i)-File\s+"([^"]+Run-KammiLiveLibraryGatewayCandidate-[a-f0-9]{12}\.ps1)"')
    }
    if (-not $runnerMatch.Success -or -not (Test-Path -LiteralPath $runnerMatch.Groups[1].Value -PathType Leaf)) {
        throw 'Offline rollback task references a missing or unrecognized gateway runner.'
    }
    $mode = 'offline_task'
}

$binDir = Join-Path $DataDir 'bin'
$installed = Join-Path $binDir ("kammi-link-gateway-live-" + $candSha.Substring(0, 12) + '.exe')
$logFile = Join-Path $DataDir 'private-logs\gateway-service.log'
$svcArgs = @(
    '--service', '--service-name', $ServiceName,
    '--bind', $bind,
    '--data-dir', "`"$DataDir`"",
    '--public-origin', $PublicOrigin,
    '--enable-hybrid-runtime-exp',
    '--hybrid-store-dir', "`"$HybridStoreDir`"",
    '--hybrid-model-dir', "`"$ModelDir`"",
    '--v3-token-file', "`"$V3TokenFile`"",
    '--live-bootstrap-generation', "`"$BootstrapGeneration`"",
    '--log-file', "`"$logFile`""
) -join ' '
$binPath = "`"$installed`" $svcArgs"

$plan = [ordered]@{
    status = 'PREFLIGHT_PASS'
    mode = $mode
    candidate_sha256 = $candSha
    predecessor = [ordered]@{ pid = $oldPid; exe = $oldExe; sha256 = $oldSha; args = $oldArgs }
    scheduled_task = [ordered]@{ present = [bool]$task; was_enabled = $taskEnabled; xml_sha256 = $taskXmlSha }
    service = [ordered]@{ name = $ServiceName; account = $ServiceAccount; binary_path = $binPath; start = 'delayed-auto'; recovery = 'restart 5s/15s/60s, reset 1 day, failure flag on' }
    tunnel_task = 'Cloudflare tunnel is managed separately by Install-KammiCloudflareTunnelTask-v01.ps1.'
}
if ($CheckOnly) { $plan | ConvertTo-Json -Depth 6; return }

# Only the mutating path requires elevation; ordinary-user check-only remains available.
$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Installation changes Windows service configuration and SeServiceLogonRight. Re-run this script in Administrator PowerShell after reviewing -CheckOnly.'
}

$cred = Get-Credential -UserName $ServiceAccount -Message "Password for $ServiceAccount, used only by the Service Control Manager."
if ($null -eq $cred) { throw 'No credential supplied; nothing changed.' }

New-Item -ItemType Directory -Force -Path $binDir, (Split-Path -Parent $logFile) | Out-Null
if (-not (Test-Path -LiteralPath $installed)) { Copy-Item -LiteralPath $CandidateExe -Destination $installed }
if ((Get-Sha $installed) -cne $candSha) { throw 'Installed copy hash mismatch.' }

function Grant-ServiceLogonRight([string]$Account) {
    $sid = (New-Object Security.Principal.NTAccount($Account)).Translate([Security.Principal.SecurityIdentifier]).Value
    $tmp = Join-Path $env:TEMP ("secpol-" + [guid]::NewGuid().ToString('n'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        & secedit.exe /export /cfg "$tmp\cur.inf" /areas USER_RIGHTS | Out-Null
        $lines = Get-Content "$tmp\cur.inf"
        $line = $lines | Where-Object { $_ -like 'SeServiceLogonRight*' }
        if ($line -and $line -match [regex]::Escape("*$sid")) { return 'already_granted' }
        $value = if ($line) { ($line -split '=', 2)[1].Trim() + ",*$sid" } else { "*$sid" }
        @('[Unicode]', 'Unicode=yes', '[Version]', 'signature="$CHICAGO$"', 'Revision=1', '[Privilege Rights]', "SeServiceLogonRight = $value") |
            Set-Content -Encoding Unicode "$tmp\new.inf"
        & secedit.exe /configure /db "$tmp\new.sdb" /cfg "$tmp\new.inf" /areas USER_RIGHTS | Out-Null
        return 'granted'
    } finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
}
$logonRight = Grant-ServiceLogonRight $ServiceAccount

$stopped = $false
$created = $false
$taskDisabled = $false
function Restore-TaskEnabledState {
    if (-not $task) { return }
    if ($taskEnabled) { Enable-ScheduledTask -TaskName $taskName | Out-Null }
    else { Disable-ScheduledTask -TaskName $taskName | Out-Null }
}
function Restore-Predecessor {
    if ($created) {
        & sc.exe stop $ServiceName | Out-Null
        Start-Sleep -Seconds 3
        & sc.exe delete $ServiceName | Out-Null
        for ($i = 0; $i -lt 30 -and (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Seconds 1 }
        if (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue) { return 'SERVICE_DELETE_PENDING; TASK_NOT_STARTED' }
    }
    if ($mode -eq 'live_predecessor' -and $stopped -and -not (Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)) {
        $p = Start-Process -FilePath $oldExe -ArgumentList $oldArgs -WindowStyle Hidden -PassThru
        for ($i = 0; $i -lt 100; $i++) {
            try { if ((Invoke-RestMethod -Uri $health -TimeoutSec 2).status -ceq 'ok') { Restore-TaskEnabledState; return "PREDECESSOR_RESTORED pid=$($p.Id)" } } catch {}
            Start-Sleep -Milliseconds 300
        }
        Restore-TaskEnabledState
        return 'PREDECESSOR_RESTART_UNVERIFIED'
    }
    Restore-TaskEnabledState
    if ($mode -eq 'offline_task') {
        if ($taskEnabled) {
            Start-ScheduledTask -TaskName $taskName
            for ($i = 0; $i -lt 100; $i++) {
                try { if ((Invoke-RestMethod -Uri $health -TimeoutSec 2).status -ceq 'ok') { return 'ORIGINAL_TASK_RESTARTED_AND_HEALTHY' } } catch {}
                Start-Sleep -Milliseconds 300
            }
            return 'ORIGINAL_TASK_RESTARTED_BUT_HEALTH_UNVERIFIED'
        }
        return 'OFFLINE_PREDECESSOR_UNCHANGED; ORIGINAL_TASK_RESTORED_DISABLED'
    }
    return 'PREDECESSOR_STILL_RUNNING'
}

try {
    if ($mode -eq 'live_predecessor') {
        $old = Get-Process -Id $oldPid
        Stop-Process -Id $oldPid
        $stopped = $true
        if (-not $old.WaitForExit(15000)) { throw 'Predecessor did not exit within 15 s.' }
    }
    if ($task -and $taskEnabled) {
        Disable-ScheduledTask -TaskName $taskName | Out-Null
        $taskDisabled = $true
    }

    New-Service -Name $ServiceName -BinaryPathName $binPath -DisplayName 'Kammi Link Gateway (Live Library)' `
        -Description 'Permanent Kammi Link gateway on 127.0.0.1:4196 with the self-maintaining Kammi Live Library.' `
        -StartupType Automatic -Credential $cred | Out-Null
    $created = $true
    & sc.exe config $ServiceName start= delayed-auto | Out-Null
    & sc.exe failure $ServiceName reset= 86400 actions= restart/5000/restart/15000/restart/60000 | Out-Null
    & sc.exe failureflag $ServiceName 1 | Out-Null
    Start-Service -Name $ServiceName

    $svcPid = $null; $h = $null
    for ($i = 0; $i -lt 150; $i++) {
        try {
            $h = Invoke-RestMethod -Uri $health -TimeoutSec 2
            $l = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)
            $svcPid = (Get-CimInstance Win32_Service -Filter "Name='$ServiceName'").ProcessId
            if ($h.status -ceq 'ok' -and $l.Count -eq 1 -and $l[0].OwningProcess -eq $svcPid -and $null -ne $h.live_library) { break }
        } catch {}
        Start-Sleep -Milliseconds 400
    }
    if ($null -eq $h -or $h.status -cne 'ok' -or $null -eq $h.live_library) { throw 'Service did not reach healthy state with live_library enabled.' }
    if ($h.hybrid_runtime_exp_enabled -ne $true) { throw 'Hybrid runtime not enabled after cutover.' }

    $adminStatus = 0
    try { Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:4196/admin/library/live/status' -TimeoutSec 5 | Out-Null }
    catch { $adminStatus = [int]$_.Exception.Response.StatusCode }
    if ($adminStatus -ne 401) { throw "Admin route did not require authentication (status $adminStatus)." }

    $publicStatus = 'skipped'
    if (-not $SkipPublicProbe) {
        try {
            Invoke-WebRequest -UseBasicParsing -Uri "$PublicOrigin/mcp/library/v1" -Method Post -Body '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' -ContentType 'application/json' -TimeoutSec 10 | Out-Null
            throw 'Public library route answered without authentication.'
        } catch {
            $r = $_.Exception.Response
            if ($null -eq $r) { throw }
            $publicStatus = [int]$r.StatusCode
            if ($publicStatus -ne 401) { throw "Public library route returned $publicStatus instead of 401." }
        }
    }

    $taskSnapshot = [ordered]@{
        present = [bool]$task
        was_enabled = $taskEnabled
        xml_sha256 = $taskXmlSha
        xml_base64 = if ($taskXml) { [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($taskXml)) } else { $null }
    }
    $receipt = [ordered]@{
        schema = 'kammi-live-library.cutover-receipt/v2'
        status = 'PERMANENT_GATEWAY_ON_LIVE_LIBRARY_SERVICE'
        utc = [DateTime]::UtcNow.ToString('o')
        mode = $mode
        service = [ordered]@{ name = $ServiceName; pid = $svcPid; account = $ServiceAccount; start = 'delayed-auto'; recovery = 'restart 5s/15s/60s'; logon_right = $logonRight }
        binary = [ordered]@{ installed = $installed; sha256 = $candSha }
        predecessor = [ordered]@{ exe = $oldExe; sha256 = $oldSha; args = $oldArgs; pid_stopped = $oldPid }
        scheduled_task = $taskSnapshot
        verification = [ordered]@{ health = $h.status; live_library = $h.live_library; admin_unauthenticated = $adminStatus; public_unauthenticated = $publicStatus }
    }
    New-Item -ItemType Directory -Force -Path $receiptDir | Out-Null
    $out = Join-Path $receiptDir ("KAMMI-LIVE-LIBRARY-CUTOVER-v02-" + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '.json')
    $receipt | ConvertTo-Json -Depth 8 | Set-Content -Encoding utf8 -LiteralPath $out
    $receipt | ConvertTo-Json -Depth 8
    "Receipt: $out"
} catch {
    $problem = $_
    $restore = Restore-Predecessor
    Write-Warning "Cutover failed: $problem -> $restore"
    throw $problem
}
