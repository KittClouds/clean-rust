#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string] $Receipt)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$r = Get-Content -LiteralPath $Receipt -Raw | ConvertFrom-Json
if ($r.schema -cne 'kammi-cloudflare-tunnel-task.receipt/v2') { throw 'Unsupported tunnel task receipt.' }
$exe = [string]$r.pinned_exe
$runner = [string]$r.runner
$running = @(Get-CimInstance Win32_Process -Filter "Name='cloudflared.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.ExecutablePath -ieq $exe })
if ($running.Count -gt 0) { throw 'The pinned cloudflared binary is running; no task or file changes were made.' }
$task = Get-ScheduledTask -TaskName ([string]$r.task_name) -ErrorAction SilentlyContinue
if ($task) {
    if (@($task.Actions).Count -ne 1 -or $task.Actions[0].Execute -cne [string]$r.action_executable -or $task.Actions[0].Arguments -cne [string]$r.action_arguments) {
        throw 'Tunnel task action differs from the receipt; refusing to remove a changed task.'
    }
    Unregister-ScheduledTask -TaskName ([string]$r.task_name) -Confirm:$false
}
if (Test-Path -LiteralPath $exe -PathType Leaf) {
    if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -cne [string]$r.cloudflared_sha256) { throw 'Pinned executable changed; retaining it.' }
    Remove-Item -LiteralPath $exe -Force
}
if (Test-Path -LiteralPath $runner -PathType Leaf) {
    if ((Get-FileHash -LiteralPath $runner -Algorithm SHA256).Hash.ToLowerInvariant() -cne [string]$r.runner_sha256) { throw 'Pinned runner changed; retaining it.' }
    Remove-Item -LiteralPath $runner -Force
}
[ordered]@{ status = 'TUNNEL_STARTUP_TASK_REMOVED'; task = $r.task_name; current_tunnel_process_left_untouched = $true; utc = [DateTime]::UtcNow.ToString('o') } | ConvertTo-Json
