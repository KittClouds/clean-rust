#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string] $Receipt)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$r = Get-Content -LiteralPath $Receipt -Raw | ConvertFrom-Json
if ($r.schema -cne 'kammi-gateway-logon-task.receipt/v2' -or $r.status -cne 'CONFIGURED_FOR_NEXT_LOGON_WITH_RESTART_POLICY') {
    throw 'Receipt does not describe a completed gateway logon-task update.'
}
$task = Get-ScheduledTask -TaskName ([string]$r.task_name) -ErrorAction Stop
if (@($task.Actions).Count -ne 1 -or $task.Actions[0].Execute -cne [string]$r.new_action_executable -or $task.Actions[0].Arguments -cne [string]$r.new_action_arguments) {
    throw 'Gateway task action changed after this receipt; refusing to overwrite it.'
}
if ([bool]$task.Settings.Enabled -ne [bool]$r.original_enabled) { throw 'Gateway task enabled state changed after this receipt; refusing to overwrite it.' }
$old = New-ScheduledTaskAction -Execute ([string]$r.original_action_executable) -Argument ([string]$r.original_action_arguments)
Set-ScheduledTask -TaskName ([string]$r.task_name) -Action $old -ErrorAction Stop | Out-Null
$after = Get-ScheduledTask -TaskName ([string]$r.task_name)
if ($after.Actions[0].Execute -cne [string]$r.original_action_executable -or $after.Actions[0].Arguments -cne [string]$r.original_action_arguments -or
    [bool]$after.Settings.Enabled -ne [bool]$r.original_enabled) { throw 'Rollback read-back did not match the saved predecessor action.' }
$out = [ordered]@{ status = 'ORIGINAL_GATEWAY_TASK_ACTION_RESTORED'; task_name = $r.task_name; current_gateway_left_running = $true; original_task_xml_sha256 = $r.original_task_xml_sha256; utc = [DateTime]::UtcNow.ToString('o') }
$out | ConvertTo-Json -Depth 4
