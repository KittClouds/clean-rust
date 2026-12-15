#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
Rolls back a v02 Live Library gateway service cutover and restores the captured launch route.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string] $CutoverReceipt,
    [string] $ServiceName = 'KammiLinkGatewayV01',
    [switch] $RestorePreviousGeneration,
    [string] $HybridRuntimeExe = 'D:\cargo-targets\kammi-hybrid-runtime\release\kammi-hybrid-runtime.exe'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$health = 'http://127.0.0.1:4196/health'
$r = Get-Content -LiteralPath $CutoverReceipt -Raw | ConvertFrom-Json
if ($r.schema -notin @('kammi-live-library.cutover-receipt/v1', 'kammi-live-library.cutover-receipt/v2')) {
    throw 'Unsupported cutover receipt schema.'
}
$mode = if ($r.PSObject.Properties.Name -contains 'mode') { [string]$r.mode } else { 'live_predecessor' }
if ($mode -notin @('live_predecessor', 'offline_task')) { throw "Unsupported predecessor mode: $mode" }

function Get-Sha([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Get-TaskXmlSha([string]$Xml) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($Xml)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}
function Normalize-TaskXml([string]$Xml) {
    [regex]::Replace($Xml, '(?is)(<Enabled>)(true|false)(</Enabled>)', '$1__ENABLED__$3')
}
function Wait-Healthy([int]$Seconds = 45) {
    for ($i = 0; $i -lt ($Seconds * 3); $i++) {
        try {
            $h = Invoke-RestMethod -Uri $health -TimeoutSec 2
            if ($h.status -ceq 'ok') { return $h }
        } catch {}
        Start-Sleep -Milliseconds 333
    }
    throw "Gateway did not become healthy within $Seconds seconds."
}
function Restore-Task([object]$Snapshot, [bool]$StartIfEnabled) {
    if (-not $Snapshot -or -not $Snapshot.present) { return 'NO_PREEXISTING_TASK' }
    $taskName = [string]$r.service.name
    $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    $expectedXml = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String([string]$Snapshot.xml_base64))
    if (-not $task) {
        Register-ScheduledTask -TaskName $taskName -Xml $expectedXml -ErrorAction Stop | Out-Null
        $task = Get-ScheduledTask -TaskName $taskName
    }
    $actualXml = Export-ScheduledTask -TaskName $taskName
    if ((Get-TaskXmlSha (Normalize-TaskXml $actualXml)) -cne (Get-TaskXmlSha (Normalize-TaskXml $expectedXml))) {
        throw "Scheduled task '$taskName' changed beyond its enabled state after cutover; refusing to overwrite it."
    }
    if ([bool]$Snapshot.was_enabled) {
        Enable-ScheduledTask -TaskName $taskName | Out-Null
        if ($StartIfEnabled) {
            Start-ScheduledTask -TaskName $taskName
            Wait-Healthy | Out-Null
        }
        return 'ORIGINAL_TASK_ENABLED_AND_STARTED'
    }
    Disable-ScheduledTask -TaskName $taskName | Out-Null
    return 'ORIGINAL_TASK_RESTORED_DISABLED'
}

$exe = [string]$r.predecessor.exe
$predArgs = [string]$r.predecessor.args
if ($mode -eq 'live_predecessor') {
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Predecessor binary missing: $exe" }
    if ((Get-Sha $exe) -cne [string]$r.predecessor.sha256) { throw 'Predecessor binary hash changed since cutover.' }
}
if ($RestorePreviousGeneration) {
    if (-not (Test-Path -LiteralPath $HybridRuntimeExe -PathType Leaf)) { throw "rollback-ops tool missing: $HybridRuntimeExe" }
    & $HybridRuntimeExe rollback-ops
    if ($LASTEXITCODE -ne 0) { throw "rollback-ops failed with exit code $LASTEXITCODE." }
}

$svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if ($svc) {
    if ($svc.Status -ne 'Stopped') {
        Stop-Service -Name $ServiceName
        $svc.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30))
    }
    & sc.exe delete $ServiceName | Out-Null
    for ($i = 0; $i -lt 30 -and (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Seconds 1 }
    if (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue) { throw 'Service deletion is still pending; no predecessor was started.' }
}
$listener = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)
if ($listener.Count -gt 0) { throw 'Port 4196 is occupied after service stop; refusing to start a duplicate predecessor.' }

if ($mode -eq 'live_predecessor') {
    $p = Start-Process -FilePath $exe -ArgumentList $predArgs -WindowStyle Hidden -PassThru
    $h = Wait-Healthy
    $taskState = Restore-Task $r.scheduled_task $false
    $result = [ordered]@{ status = 'ROLLED_BACK_TO_LIVE_PREDECESSOR'; mode = $mode; pid = $p.Id; exe = $exe; health = $h.status; scheduled_task = $taskState }
} else {
    $taskState = Restore-Task $r.scheduled_task $true
    $result = [ordered]@{ status = if ($taskState -eq 'ORIGINAL_TASK_ENABLED_AND_STARTED') { 'ROLLED_BACK_AND_HEALTHY' } else { 'ROLLED_BACK_TO_ORIGINAL_OFFLINE_STATE' }; mode = $mode; scheduled_task = $taskState }
}
$receiptDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'receipts'
New-Item -ItemType Directory -Force -Path $receiptDir | Out-Null
$out = Join-Path $receiptDir ("KAMMI-LIVE-LIBRARY-ROLLBACK-v02-" + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '.json')
$result.utc = [DateTime]::UtcNow.ToString('o')
$result.cutover_receipt = (Resolve-Path -LiteralPath $CutoverReceipt).Path
$result | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 -LiteralPath $out
$result | ConvertTo-Json -Depth 6
"Receipt: $out"
