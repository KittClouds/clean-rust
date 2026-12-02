#Requires -Version 5.1
<#
.SYNOPSIS
Pins the verified Cloudflare tunnel executable and registers a user-logon recovery task.
.DESCRIPTION
The task starts only on a future interactive logon. It does not launch or restart a tunnel now.
The existing token is referenced by file path and is never read, copied, or printed.
#>
[CmdletBinding()]
param(
    [switch] $CheckOnly,
    [string] $CloudflaredExe = (Get-Command cloudflared.exe -ErrorAction Stop).Source,
    [string] $TunnelId = '06e4dba3-0758-4967-b475-f7c17c68d171',
    [string] $TokenFile = (Join-Path $env:LOCALAPPDATA 'KammiLinkV01\secrets\cloudflare_tunnel.token'),
    [string] $TaskName = 'KammiCloudflareTunnelV01',
    [switch] $RepairExisting
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$localRoot = Join-Path $env:LOCALAPPDATA 'KammiLinkV01'
$binDir = Join-Path $localRoot 'bin'
$receiptDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'receipts'
$taskRunnerSource = Join-Path $PSScriptRoot 'Start-KammiCloudflareTunnel-v01.ps1'
$account = "$env:USERDOMAIN\$env:USERNAME"

if (-not (Test-Path -LiteralPath $CloudflaredExe -PathType Leaf)) { throw "cloudflared executable missing: $CloudflaredExe" }
if (-not (Test-Path -LiteralPath $TokenFile -PathType Leaf)) { throw "Cloudflare token file is missing (contents not read): $TokenFile" }
if (-not (Test-Path -LiteralPath $taskRunnerSource -PathType Leaf)) { throw "Task runner source is missing: $taskRunnerSource" }
$signature = Get-AuthenticodeSignature -FilePath $CloudflaredExe
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?i)Cloudflare') {
    throw 'The source cloudflared executable does not have a valid Cloudflare signature.'
}
$binaryHash = (Get-FileHash -LiteralPath $CloudflaredExe -Algorithm SHA256).Hash.ToLowerInvariant()
$runnerHash = (Get-FileHash -LiteralPath $taskRunnerSource -Algorithm SHA256).Hash.ToLowerInvariant()
$pinnedExe = Join-Path $binDir ("cloudflared-" + $binaryHash.Substring(0, 12) + '.exe')
$pinnedRunner = Join-Path $binDir ("start-cloudflared-" + $runnerHash.Substring(0, 12) + '.ps1')
$powershell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path -LiteralPath $powershell -PathType Leaf)) { throw "Stable Windows PowerShell executable missing: $powershell" }
$actionArgs = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -CloudflaredExe "{1}" -ExpectedSha256 "{2}" -TunnelId "{3}" -TokenFile "{4}"' -f $pinnedRunner, $pinnedExe, $binaryHash, $TunnelId, $TokenFile
$action = New-ScheduledTaskAction -Execute $powershell -Argument $actionArgs

$existingTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
$priorOwnedReceipt = $null
if ($existingTask) {
    if (@($existingTask.Actions).Count -ne 1) { throw "Task '$TaskName' has multiple actions; it was not changed." }
    if ($existingTask.Actions[0].Execute -ceq $powershell -and $existingTask.Actions[0].Arguments -ceq $actionArgs) {
        $status = if ($existingTask.Settings.Enabled) { 'ALREADY_CONFIGURED' } else { 'EXISTING_TASK_DISABLED' }
    } else {
        if (Test-Path -LiteralPath $receiptDir -PathType Container) {
            foreach ($f in (Get-ChildItem -LiteralPath $receiptDir -Filter 'KAMMI-CLOUDFLARE-TUNNEL-TASK-v01-*.json' | Sort-Object Name -Descending)) {
                try {
                    $candidateReceipt = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json
                    if ($candidateReceipt.task_name -ceq $TaskName -and
                        $candidateReceipt.action_executable -ceq [string]$existingTask.Actions[0].Execute -and
                        $candidateReceipt.action_arguments -ceq [string]$existingTask.Actions[0].Arguments -and
                        $candidateReceipt.pinned_exe -ceq $pinnedExe -and
                        $candidateReceipt.cloudflared_sha256 -ceq $binaryHash -and
                        $candidateReceipt.tunnel_id -ceq $TunnelId -and
                        $candidateReceipt.token_file_path -ceq $TokenFile) { $priorOwnedReceipt = $candidateReceipt; break }
                } catch {}
            }
        }
        if (-not $priorOwnedReceipt) { throw "Task '$TaskName' has an unrecognized action; it was not changed." }
        $status = 'KNOWN_TASK_ACTION_UPDATE_AVAILABLE'
    }
} else { $status = 'READY_TO_REGISTER' }

$processes = @(Get-CimInstance Win32_Process -Filter "Name='cloudflared.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -match [regex]::Escape($TunnelId) -and $_.CommandLine -match '(?i)tunnel\s+run' })
$plan = [ordered]@{
    status = if ($CheckOnly) { 'PREFLIGHT_PASS' } else { $status }
    action = 'Register startup/recovery task only; do not start or stop tunnel now.'
    task_name = $TaskName
    account = $account
    trigger = 'At the next interactive logon for this Windows account'
    task_state = $status
    current_matching_tunnel_processes = $processes.Count
    source_exe = $CloudflaredExe
    source_signature = $signature.Status
    source_signer = $signature.SignerCertificate.Subject
    pinned_exe = $pinnedExe
    cloudflared_sha256 = $binaryHash
    runner_source = $taskRunnerSource
    runner_sha256 = $runnerHash
    pinned_runner = $pinnedRunner
    powershell_executable = $powershell
    token_file_path_only = $TokenFile
    token_contents_read = $false
    oauth_or_dns_changes = $false
}
if ($CheckOnly) { $plan | ConvertTo-Json -Depth 5; return }
if ($existingTask -and -not $RepairExisting) { $plan | ConvertTo-Json -Depth 5; return }
if ($existingTask -and -not $priorOwnedReceipt -and -not ($existingTask.Actions[0].Execute -ceq $powershell -and $existingTask.Actions[0].Arguments -ceq $actionArgs)) {
    throw 'Repair flag is set but the prior task action is not attested by a matching local receipt.'
}

New-Item -ItemType Directory -Force -Path $binDir | Out-Null
if (Test-Path -LiteralPath $pinnedExe) {
    if ((Get-FileHash -LiteralPath $pinnedExe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $binaryHash) { throw 'Pinned binary path exists with a different hash.' }
} else { Copy-Item -LiteralPath $CloudflaredExe -Destination $pinnedExe }
if (Test-Path -LiteralPath $pinnedRunner) {
    if ((Get-FileHash -LiteralPath $pinnedRunner -Algorithm SHA256).Hash.ToLowerInvariant() -cne $runnerHash) { throw 'Pinned runner path exists with a different hash.' }
} else { Copy-Item -LiteralPath $taskRunnerSource -Destination $pinnedRunner }
if ((Get-AuthenticodeSignature -FilePath $pinnedExe).Status -ne 'Valid' -or (Get-FileHash -LiteralPath $pinnedExe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $binaryHash) {
    throw 'Pinned cloudflared copy failed signature/hash verification.'
}

$trigger = New-ScheduledTaskTrigger -AtLogOn -User $account
$principal = New-ScheduledTaskPrincipal -UserId $account -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$taskDescription = 'Starts the pinned Kammi Cloudflare tunnel at interactive logon; token remains in its protected local file.'
if ($existingTask) {
    if ($priorOwnedReceipt -and ($existingTask.Actions[0].Execute -cne $priorOwnedReceipt.action_executable -or $existingTask.Actions[0].Arguments -cne $priorOwnedReceipt.action_arguments)) {
        throw 'Existing task changed after the prior installer receipt; refusing repair.'
    }
    Set-ScheduledTask -TaskName $TaskName -Action $action -ErrorAction Stop | Out-Null
} else {
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings `
        -Description $taskDescription -ErrorAction Stop | Out-Null
}
$task = Get-ScheduledTask -TaskName $TaskName
if (-not $task.Settings.Enabled -or @($task.Actions).Count -ne 1 -or $task.Actions[0].Execute -cne $powershell -or $task.Actions[0].Arguments -cne $actionArgs) {
    throw 'Registered task read-back does not match the intended definition.'
}

New-Item -ItemType Directory -Force -Path $receiptDir | Out-Null
$receipt = [ordered]@{
    schema = 'kammi-cloudflare-tunnel-task.receipt/v1'
    status = if ($existingTask) { 'REPAIRED_FOR_NEXT_INTERACTIVE_LOGON' } else { 'REGISTERED_FOR_NEXT_INTERACTIVE_LOGON' }
    utc = [DateTime]::UtcNow.ToString('o')
    task_name = $TaskName
    account = $account
    tunnel_id = $TunnelId
    token_file_path = $TokenFile
    token_contents_read = $false
    pinned_exe = $pinnedExe
    cloudflared_sha256 = $binaryHash
    signer = $signature.SignerCertificate.Subject
    runner = $pinnedRunner
    runner_sha256 = $runnerHash
    action_executable = $powershell
    action_arguments = $actionArgs
    current_process_left_untouched = $true
}
$out = Join-Path $receiptDir ("KAMMI-CLOUDFLARE-TUNNEL-TASK-v01-" + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '.json')
$receipt | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 -LiteralPath $out
$receipt | ConvertTo-Json -Depth 5
"Receipt: $out"
