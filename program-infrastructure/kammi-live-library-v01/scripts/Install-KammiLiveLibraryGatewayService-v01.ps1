#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
Cuts the permanent Kammi Link gateway (127.0.0.1:4196) over to the qualified Kammi Live Library
build, hosted by the Windows Service Control Manager with automatic start and crash recovery.

.DESCRIPTION
Owner-run, elevated. Nothing here is executed by an agent.

1. Preflight (read-only): candidate hash matches the qualification receipt, live gateway health,
   exact listener identity on 4196 (by PID and executable path, never by image name), operational
   hybrid store, model, V3 Worker token file present (never read).
2. Installs the candidate as an immutable, versioned copy under %LOCALAPPDATA%\KammiLinkV01\bin.
3. Grants the service account "Log on as a service" (SeServiceLogonRight) if missing.
4. Stops ONLY the verified predecessor PID, creates service KammiLinkGatewayV01 (delayed automatic
   start, restart-on-failure 5 s / 15 s / 60 s, failure flag for non-crash exits), starts it.
5. Verifies health, the live_library block, listener ownership, admin-route authentication, and the
   public OAuth challenge. Any failure rolls back: the service is removed and the predecessor
   binary is restarted with its exact previous arguments.

The service account password is requested by the Windows credential dialog (Get-Credential). It is
never written, logged, or echoed. No other credential is read.

.PARAMETER CheckOnly
Run preflight only and print the planned service command line.
#>
[CmdletBinding()]
param(
    [switch] $CheckOnly,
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
$receiptDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'receipts'

function Get-Sha([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

# ---------------------------------------------------------------- preflight (read-only)
if (-not (Test-Path -LiteralPath $CandidateExe -PathType Leaf)) { throw "Candidate missing: $CandidateExe" }
$candSha = Get-Sha $CandidateExe
if ($candSha -cne $ExpectedCandidateSha256.ToLowerInvariant()) { throw "Candidate hash $candSha does not match the qualified hash." }
foreach ($p in @($HybridStoreDir, $ModelDir)) { if (-not (Test-Path -LiteralPath $p -PathType Container)) { throw "Missing directory: $p" } }
if (-not (Test-Path -LiteralPath (Join-Path $HybridStoreDir 'CURRENT.json') -PathType Leaf)) { throw 'Operational hybrid store has no CURRENT.json' }
if (-not (Test-Path -LiteralPath $V3TokenFile -PathType Leaf)) { throw "V3 Worker token file not present (it is referenced by path only): $V3TokenFile" }
if (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue) { throw "Service '$ServiceName' already exists; use the rollback script first if re-installing." }

$before = Invoke-RestMethod -Uri $health -TimeoutSec 5
if ($before.status -cne 'ok' -or $before.library_enabled -ne $true) { throw 'Live gateway is not healthy; refusing to cut over.' }
$listen = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen)
if ($listen.Count -ne 1) { throw 'Expected exactly one listener on 127.0.0.1:4196' }
$oldPid = [int]$listen[0].OwningProcess
$oldCim = Get-CimInstance Win32_Process -Filter "ProcessId=$oldPid"
$oldExe = $oldCim.ExecutablePath
$oldCmd = $oldCim.CommandLine
if ($oldExe -notlike '*kammi-link-gateway.exe') { throw "Listener on 4196 is not a kammi-link-gateway: $oldExe" }
$oldArgs = $oldCmd.Substring($oldCmd.IndexOf('.exe') + 4).Trim().TrimStart('"').Trim()
$oldSha = Get-Sha $oldExe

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
    candidate_sha256 = $candSha
    predecessor = [ordered]@{ pid = $oldPid; exe = $oldExe; sha256 = $oldSha; args = $oldArgs }
    service = [ordered]@{ name = $ServiceName; account = $ServiceAccount; binary_path = $binPath; start = 'delayed-auto'; recovery = 'restart 5s/15s/60s, reset 1 day, failure flag on' }
    stale_scheduled_task = (Get-ScheduledTask -TaskName 'KammiLinkGatewayV01' -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.State })
}
if ($CheckOnly) { $plan | ConvertTo-Json -Depth 5; return }

# ---------------------------------------------------------------- credential (Windows dialog only)
$cred = Get-Credential -UserName $ServiceAccount -Message "Password for the account that will run $ServiceName (used only by the Service Control Manager)."
if ($null -eq $cred) { throw 'No credential supplied; nothing changed.' }

# ---------------------------------------------------------------- install versioned binary
New-Item -ItemType Directory -Force -Path $binDir, (Split-Path -Parent $logFile) | Out-Null
if (-not (Test-Path -LiteralPath $installed)) { Copy-Item -LiteralPath $CandidateExe -Destination $installed }
if ((Get-Sha $installed) -cne $candSha) { throw 'Installed copy hash mismatch.' }

# ---------------------------------------------------------------- SeServiceLogonRight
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

# ---------------------------------------------------------------- cut over (with rollback)
$stopped = $false
$created = $false
function Restore-Predecessor {
    if ($created) {
        & sc.exe stop $ServiceName | Out-Null
        Start-Sleep -Seconds 3
        & sc.exe delete $ServiceName | Out-Null
    }
    if ($stopped -and -not (Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)) {
        $p = Start-Process -FilePath $oldExe -ArgumentList $oldArgs -WindowStyle Hidden -PassThru
        for ($i = 0; $i -lt 100; $i++) {
            try { if ((Invoke-RestMethod -Uri $health -TimeoutSec 2).status -ceq 'ok') { return "PREDECESSOR_RESTORED pid=$($p.Id)" } } catch {}
            Start-Sleep -Milliseconds 300
        }
        return 'PREDECESSOR_RESTART_UNVERIFIED'
    }
    return 'PREDECESSOR_STILL_RUNNING'
}

try {
    $old = Get-Process -Id $oldPid
    Stop-Process -Id $oldPid
    $stopped = $true
    if (-not $old.WaitForExit(15000)) { throw 'Predecessor did not exit within 15 s.' }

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

    # admin route must refuse unauthenticated callers
    $adminStatus = 0
    try { Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:4196/admin/library/live/status' -TimeoutSec 5 | Out-Null } catch { $adminStatus = [int]$_.Exception.Response.StatusCode }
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

    $task = Get-ScheduledTask -TaskName 'KammiLinkGatewayV01' -ErrorAction SilentlyContinue
    if ($task) { Disable-ScheduledTask -TaskName 'KammiLinkGatewayV01' | Out-Null }

    $receipt = [ordered]@{
        schema = 'kammi-live-library.cutover-receipt/v1'
        status = 'PERMANENT_GATEWAY_ON_LIVE_LIBRARY_SERVICE'
        utc = [DateTime]::UtcNow.ToString('o')
        service = [ordered]@{ name = $ServiceName; pid = $svcPid; account = $ServiceAccount; start = 'delayed-auto'; recovery = 'restart 5s/15s/60s'; logon_right = $logonRight }
        binary = [ordered]@{ installed = $installed; sha256 = $candSha }
        predecessor = [ordered]@{ exe = $oldExe; sha256 = $oldSha; args = $oldArgs; pid_stopped = $oldPid }
        verification = [ordered]@{ health = $h.status; live_library = $h.live_library; admin_unauthenticated = $adminStatus; public_unauthenticated = $publicStatus }
        stale_scheduled_task_disabled = [bool]$task
    }
    New-Item -ItemType Directory -Force -Path $receiptDir | Out-Null
    $out = Join-Path $receiptDir ("KAMMI-LIVE-LIBRARY-CUTOVER-" + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '.json')
    $receipt | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 -LiteralPath $out
    $receipt | ConvertTo-Json -Depth 6
    "Receipt: $out"
} catch {
    $problem = $_
    $restore = Restore-Predecessor
    Write-Warning "Cutover failed: $problem -> $restore"
    throw $problem
}
