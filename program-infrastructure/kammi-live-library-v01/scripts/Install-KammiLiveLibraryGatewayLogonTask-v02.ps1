#Requires -Version 5.1
<#
.SYNOPSIS
Repairs the existing user-level gateway launch task to run the pinned, qualified candidate.
.DESCRIPTION
Changes only its action. The current gateway process, task triggers, identity, permissions, and
workspace remain untouched. This is a no-admin persistence route; it starts at user logon.
#>
[CmdletBinding()]
param(
    [switch] $CheckOnly,
    [string] $CandidateExe = 'D:\cargo-targets\kammi-live-library-v01\release\kammi-link-gateway.exe',
    [Parameter(Mandatory = $true)][string] $ExpectedSha256,
    [string] $TaskName = 'KammiLinkGatewayV01',
    [string] $DataDir = (Join-Path $env:LOCALAPPDATA 'KammiLinkV01'),
    [string] $PublicOrigin = 'https://kammi-link.kittcloudworx.dpdns.org',
    [string] $HybridStoreDir = (Join-Path $env:LOCALAPPDATA 'KammiHybridRuntime\fob01-operational')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
if (-not $task.Settings.Enabled) { throw "Gateway task '$TaskName' is disabled; refusing an implicit enable." }
if (@($task.Actions).Count -ne 1) { throw 'Gateway task must contain exactly one action.' }
if (-not (Test-Path -LiteralPath $CandidateExe -PathType Leaf)) { throw "Candidate missing: $CandidateExe" }
if (-not (Test-Path -LiteralPath (Join-Path $HybridStoreDir 'CURRENT.json') -PathType Leaf)) { throw 'Operational hybrid CURRENT.json is missing.' }
$candidateHash = (Get-FileHash -LiteralPath $CandidateExe -Algorithm SHA256).Hash.ToLowerInvariant()
if ($candidateHash -cne $ExpectedSha256.ToLowerInvariant()) { throw "Candidate hash mismatch: $candidateHash" }
$runnerSource = Join-Path $PSScriptRoot 'Run-KammiLiveLibraryGatewayCandidate-v02.ps1'
if (-not (Test-Path -LiteralPath $runnerSource -PathType Leaf)) { throw "Runner source missing: $runnerSource" }
$runnerHash = (Get-FileHash -LiteralPath $runnerSource -Algorithm SHA256).Hash.ToLowerInvariant()
$runtimeBin = Join-Path $DataDir 'bin'
$pinnedExe = Join-Path $runtimeBin ("kammi-link-gateway-live-" + $candidateHash.Substring(0,12) + '.exe')
$pinnedRunner = Join-Path $runtimeBin ("Run-KammiLiveLibraryGatewayCandidate-" + $runnerHash.Substring(0,12) + '.ps1')
$powershell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path -LiteralPath $powershell -PathType Leaf)) { throw "Stable Windows PowerShell missing: $powershell" }
$currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
try { $taskSid = ([Security.Principal.NTAccount]::new([string]$task.Principal.UserId)).Translate([Security.Principal.SecurityIdentifier]).Value }
catch { $taskSid = [string]$task.Principal.UserId }
if ($taskSid -ne $currentSid) { throw "Task principal '$($task.Principal.UserId)' is not the current Windows account; refusing to repoint it." }
$taskXml = Export-ScheduledTask -TaskName $TaskName
$taskBytes = [Text.Encoding]::UTF8.GetBytes($taskXml)
$taskSha = [Security.Cryptography.SHA256]::Create()
try { $taskHash = ([BitConverter]::ToString($taskSha.ComputeHash($taskBytes))).Replace('-', '').ToLowerInvariant() }
finally { $taskSha.Dispose() }
$triggerKinds = @($task.Triggers | ForEach-Object { $_.CimClass.CimClassName })
if (-not ($triggerKinds -match 'Logon')) { throw 'Existing gateway task has no logon trigger.' }
$actionArguments = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -CandidateExe "{1}" -ExpectedSha256 "{2}" -DataDir "{3}" -PublicOrigin "{4}" -HybridStoreDir "{5}"' -f $pinnedRunner,$pinnedExe,$candidateHash,$DataDir,$PublicOrigin,$HybridStoreDir
$newAction = New-ScheduledTaskAction -Execute $powershell -Argument $actionArguments
$isAlready = $task.Actions[0].Execute -ceq $powershell -and $task.Actions[0].Arguments -ceq $actionArguments
$knownOld = ([string]$task.Actions[0].Arguments -match '(?i)Run-KammiLinkGatewayDaemon-v01\.ps1')
$knownCandidateRunner = ([string]$task.Actions[0].Arguments -match '(?i)Run-KammiLiveLibraryGatewayCandidate-[a-f0-9]{12}\.ps1')
if (-not $isAlready -and -not $knownOld -and -not $knownCandidateRunner) { throw "Existing task action is not a recognized Kammi gateway runner; it was not changed." }
if ($knownOld) {
    $oldPath = [regex]::Match([string]$task.Actions[0].Arguments,'(?i)-File\s+"([^"]*Run-KammiLinkGatewayDaemon-v01\.ps1)"')
    if (-not $oldPath.Success -or -not (Test-Path -LiteralPath $oldPath.Groups[1].Value -PathType Leaf)) { throw 'Known predecessor task runner is missing.' }
}
$listener = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)
$plan = [ordered]@{
    status = if ($CheckOnly) { 'PREFLIGHT_PASS' } elseif ($isAlready) { 'ALREADY_CONFIGURED' } else { 'READY_TO_REPOINT_EXISTING_TASK' }
    task_name = $TaskName
    task_enabled = [bool]$task.Settings.Enabled
    task_principal = [string]$task.Principal.UserId
    task_logon_trigger_present = [bool]($triggerKinds -match 'Logon')
    restart_count = $task.Settings.RestartCount
    restart_interval = [string]$task.Settings.RestartInterval
    execution_limit = [string]$task.Settings.ExecutionTimeLimit
    current_listener_pids = @($listener | Select-Object -ExpandProperty OwningProcess)
    old_action_executable = [string]$task.Actions[0].Execute
    candidate_sha256 = $candidateHash
    pinned_candidate = $pinnedExe
    runner_sha256 = $runnerHash
    pinned_runner = $pinnedRunner
    new_action_executable = $powershell
    new_action_arguments = $actionArguments
    modifies_current_gateway = $false
    network_or_oauth_changes = $false
}
if ($CheckOnly -or $isAlready) { $plan | ConvertTo-Json -Depth 5; return }

New-Item -ItemType Directory -Force -Path $runtimeBin | Out-Null
if (Test-Path -LiteralPath $pinnedExe) {
    if ((Get-FileHash -LiteralPath $pinnedExe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $candidateHash) { throw 'Pinned gateway path exists with a different hash.' }
} else { Copy-Item -LiteralPath $CandidateExe -Destination $pinnedExe }
if (Test-Path -LiteralPath $pinnedRunner) {
    if ((Get-FileHash -LiteralPath $pinnedRunner -Algorithm SHA256).Hash.ToLowerInvariant() -cne $runnerHash) { throw 'Pinned runner path exists with a different hash.' }
} else { Copy-Item -LiteralPath $runnerSource -Destination $pinnedRunner }
if ((Get-FileHash -LiteralPath $pinnedExe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $candidateHash -or
    (Get-FileHash -LiteralPath $pinnedRunner -Algorithm SHA256).Hash.ToLowerInvariant() -cne $runnerHash) { throw 'Pinned copy verification failed.' }

$receiptDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'receipts'
New-Item -ItemType Directory -Force -Path $receiptDir | Out-Null
$receiptPath = Join-Path $receiptDir ("KAMMI-GATEWAY-LOGON-TASK-v02-" + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '.json')
$receipt = [ordered]@{
    schema = 'kammi-gateway-logon-task.receipt/v2'
    status = 'PREPARED'
    utc = [DateTime]::UtcNow.ToString('o')
    task_name = $TaskName
    original_task_xml_sha256 = $taskHash
    original_task_xml_base64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($taskXml))
    original_action_executable = [string]$task.Actions[0].Execute
    original_action_arguments = [string]$task.Actions[0].Arguments
    original_enabled = [bool]$task.Settings.Enabled
    new_action_executable = $powershell
    new_action_arguments = $actionArguments
    pinned_candidate = $pinnedExe
    candidate_sha256 = $candidateHash
    pinned_runner = $pinnedRunner
    runner_sha256 = $runnerHash
    existing_gateway_pid_left_untouched = @($listener | Select-Object -ExpandProperty OwningProcess)
}
$receipt | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 -LiteralPath $receiptPath
try {
    Set-ScheduledTask -TaskName $TaskName -Action $newAction -ErrorAction Stop | Out-Null
    $after = Get-ScheduledTask -TaskName $TaskName
    if (-not $after.Settings.Enabled -or $after.Principal.UserId -ne $task.Principal.UserId -or @($after.Triggers).Count -ne @($task.Triggers).Count -or
        $after.Actions[0].Execute -cne $powershell -or $after.Actions[0].Arguments -cne $actionArguments -or
        [string]$after.Settings.ExecutionTimeLimit -ne [string]$task.Settings.ExecutionTimeLimit -or
        [string]$after.Settings.RestartInterval -ne [string]$task.Settings.RestartInterval -or
        [int]$after.Settings.RestartCount -ne [int]$task.Settings.RestartCount) {
        throw 'Task read-back differs from requested action or changed a protected task setting.'
    }
    $receipt.status = 'CONFIGURED_FOR_NEXT_LOGON_WITH_RESTART_POLICY'
    $receipt | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 -LiteralPath $receiptPath
} catch {
    $err = $_
    try { Set-ScheduledTask -TaskName $TaskName -Action (New-ScheduledTaskAction -Execute $task.Actions[0].Execute -Argument $task.Actions[0].Arguments) | Out-Null } catch {}
    throw $err
}
$receipt | ConvertTo-Json -Depth 6
"Receipt: $receiptPath"
