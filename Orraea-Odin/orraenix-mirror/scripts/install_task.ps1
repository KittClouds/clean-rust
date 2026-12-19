param(
    [string]$Python = (Get-Command python.exe -ErrorAction Stop).Source
)

$ErrorActionPreference = 'Stop'
$TaskName = 'ORRAENIX-Odin-Mirror-Sync'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$Worker = Join-Path $PSScriptRoot 'mirror_worker.py'
$Arguments = "-I -B `"$Worker`" --watch --poll-seconds 300"
$UserId = "$env:USERDOMAIN\$env:USERNAME"

if (-not (Test-Path -LiteralPath $Worker -PathType Leaf)) {
    throw 'Mirror worker script is missing.'
}

$Action = New-ScheduledTaskAction -Execute $Python -Argument $Arguments -WorkingDirectory $Repo
$Trigger = New-ScheduledTaskTrigger -AtLogOn -User $UserId
$Principal = New-ScheduledTaskPrincipal -UserId $UserId -LogonType Interactive -RunLevel Limited
$Settings = New-ScheduledTaskSettingsSet `
    -MultipleInstances IgnoreNew `
    -StartWhenAvailable `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 5 `
    -RestartInterval (New-TimeSpan -Minutes 1) `
    -Hidden

Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Principal $Principal -Settings $Settings -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName
Write-Output "Started hidden task $TaskName. Worker logs are under D:\orraenix-r08-live\odin-library-mirror\logs."
