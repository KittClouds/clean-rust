#Requires -Version 5.1
<#
.SYNOPSIS
Registers and starts the persistent Windows Scheduled Task KammiLinkGatewayV01 for the permanent Kammi Link gateway on 127.0.0.1:4196.
#>
[CmdletBinding()]
param(
    [string]$TaskName = "KammiLinkGatewayV01",
    [string]$Bind = "127.0.0.1:4196",
    [string]$DataDir = (Join-Path $env:LOCALAPPDATA "KammiLinkV01"),
    [string]$PublicOrigin = "https://kammi-link.kittcloudworx.dpdns.org",
    [string]$HybridStoreDir = (Join-Path $env:LOCALAPPDATA "KammiHybridRuntime\fob01-operational")
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$runner = 'C:\code land\clean-rust\program-infrastructure\kammi-link-v01\scripts\Run-KammiLinkGatewayDaemon-v01.ps1'
if (-not (Test-Path -LiteralPath $runner -PathType Leaf)) {
    throw "Missing daemon runner script: $runner"
}

$existing = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($existing) {
    try { Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue } catch {}
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
}

# Stop any stray listener holding 127.0.0.1:4196 before starting the scheduled task
$listen = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)
foreach ($l in $listen) {
    $pr = Get-Process -Id $l.OwningProcess -ErrorAction SilentlyContinue
    if ($pr) {
        Stop-Process -Id $pr.Id -Force -ErrorAction SilentlyContinue
        $null = $pr.WaitForExit(5000)
    }
}

$userId = "$env:USERDOMAIN\$env:USERNAME"
$actionArgs = "-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$runner`" -Bind `"$Bind`" -DataDir `"$DataDir`" -PublicOrigin `"$PublicOrigin`" -HybridStoreDir `"$HybridStoreDir`""
$action = New-ScheduledTaskAction -Execute "C:\WINDOWS\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument $actionArgs
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $userId
$principal = New-ScheduledTaskPrincipal -UserId $userId -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 3 `
    -RestartInterval (New-TimeSpan -Minutes 1) `
    -MultipleInstances IgnoreNew

$null = Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description "Persistent Kammi Link V01 gateway (L0 + Lab Library + Operational Hybrid Runtime)" -Force
Start-ScheduledTask -TaskName $TaskName

$health = $null
for ($i = 0; $i -lt 50; $i++) {
    Start-Sleep -Milliseconds 250
    try {
        $health = Invoke-RestMethod -Uri ("http://{0}/health" -f $Bind) -TimeoutSec 2
        if ($health.status -ceq 'ok') { break }
    } catch {}
}
if ($null -eq $health -or $health.status -cne 'ok') {
    throw "Scheduled task '$TaskName' failed to bring healthy gateway up on http://$Bind/health"
}

$taskInfo = Get-ScheduledTask -TaskName $TaskName
$listenAfter = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)
[ordered]@{
    task_name = $TaskName
    task_state = [string]$taskInfo.State
    principal_user = $userId
    listener_pids = @($listenAfter | Select-Object -ExpandProperty OwningProcess)
    health = $health
} | ConvertTo-Json -Depth 5
