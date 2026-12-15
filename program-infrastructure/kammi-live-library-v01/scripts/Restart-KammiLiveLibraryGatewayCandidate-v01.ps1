#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$CandidateExe,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ExpectedSha256,
    [switch]$CheckOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$taskName = 'KammiLinkGatewayV01'
$healthUri = 'http://127.0.0.1:4196/health'
$installer = Join-Path $PSScriptRoot 'Install-KammiLiveLibraryGatewayLogonTask-v02.ps1'

function Get-Listener {
    Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue
}

function Wait-Gateway {
    $deadline = [DateTime]::UtcNow.AddSeconds(90)
    do {
        try {
            $health = Invoke-RestMethod -Uri $healthUri -TimeoutSec 2
            if ($health.status -eq 'ok' -and $health.live_library.enabled) { return $health }
        } catch {}
        Start-Sleep -Milliseconds 400
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'The Live Library gateway failed its health check.'
}

function Get-PinnedImage($Action) {
    $image = [regex]::Match($Action.Arguments, '-CandidateExe\s+"([^"]+)"')
    $sha = [regex]::Match($Action.Arguments, '-ExpectedSha256\s+"([0-9a-fA-F]{64})"')
    if (-not ($image.Success -and $sha.Success)) { throw 'The current task does not have a pinned image.' }
    $hash = (Get-FileHash -LiteralPath $image.Groups[1].Value).Hash
    if ($hash -ine $sha.Groups[1].Value) { throw 'The current task image has changed.' }
    [pscustomobject]@{ Path = $image.Groups[1].Value; Hash = $hash }
}

function Assert-ListenerImage($Listener, $Pinned) {
    $pidToCheck = $Listener.OwningProcess
    $running = Get-CimInstance Win32_Process -Filter "ProcessId=$pidToCheck"
    if (-not $running -or -not $running.ExecutablePath) {
        throw 'The running gateway path cannot be verified. Run this from the owner''s elevated PowerShell.'
    }
    if ((Get-FileHash -LiteralPath $running.ExecutablePath).Hash -ine $Pinned.Hash) {
        throw 'The running gateway does not match the task''s pinned build.'
    }
}

function Stop-VerifiedGateway($Pinned) {
    $listeners = @(Get-Listener)
    if ($listeners.Count -gt 1) { throw 'Unexpected multiple gateway listeners.' }
    if ($listeners.Count -eq 1) { Assert-ListenerImage $listeners[0] $Pinned }
    if ((Get-ScheduledTask -TaskName $taskName).State -eq 'Running') {
        Stop-ScheduledTask -TaskName $taskName
    }
    if ($listeners.Count -eq 1) {
        $remaining = @(Get-Listener)
        if ($remaining.Count -gt 1 -or
            ($remaining.Count -eq 1 -and $remaining[0].OwningProcess -ne $listeners[0].OwningProcess)) {
            throw 'Another process took over the gateway port.'
        }
        if ($remaining.Count) {
            Assert-ListenerImage $remaining[0] $Pinned
            Stop-Process -Id $remaining[0].OwningProcess
        }
    }
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    while (@(Get-Listener).Count -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 250 }
    if (@(Get-Listener).Count) { throw 'The gateway port did not close.' }
}

$task = Get-ScheduledTask -TaskName $taskName
if ($task.State -ne 'Running' -or @($task.Actions).Count -ne 1) { throw 'Expected one running gateway task action.' }
$oldAction = $task.Actions[0]
$oldImage = Get-PinnedImage $oldAction
$listeners = @(Get-Listener)
if ($listeners.Count -ne 1) { throw 'Expected one live gateway listener.' }
Assert-ListenerImage $listeners[0] $oldImage
$before = Wait-Gateway
$null = & $installer -CandidateExe $CandidateExe -ExpectedSha256 $ExpectedSha256 -CheckOnly
if ($CheckOnly) {
    [pscustomobject]@{ status = 'ready'; previous_hash = $oldImage.Hash; pending_before = $before.live_library.queue_pending }
    return
}
if ($oldImage.Hash -ieq $ExpectedSha256) {
    [pscustomobject]@{ status = 'already_running'; pending = $before.live_library.queue_pending }
    return
}

$newImage = $null
try {
    $null = & $installer -CandidateExe $CandidateExe -ExpectedSha256 $ExpectedSha256
    $newImage = Get-PinnedImage (Get-ScheduledTask -TaskName $taskName).Actions[0]
    if ($newImage.Hash -ine $ExpectedSha256) { throw 'The saved action does not point to the new build.' }
    Write-Host 'Restarting the gateway with the registration queue repair.'
    Stop-VerifiedGateway $oldImage
    Start-ScheduledTask -TaskName $taskName
    $after = Wait-Gateway
    Assert-ListenerImage (Get-Listener) $newImage
    [pscustomobject]@{
        status = 'deployed'
        candidate_sha256 = $newImage.Hash.ToLowerInvariant()
        pending_before = $before.live_library.queue_pending
        pending_after = $after.live_library.queue_pending
    }
} catch {
    $failure = $_
    if ($newImage) {
        $current = @(Get-Listener)
        if ($current.Count -eq 1 -and $current[0].OwningProcess -ne $listeners[0].OwningProcess) {
            Stop-VerifiedGateway $newImage
        }
    }
    Set-ScheduledTask -TaskName $taskName -Action $oldAction | Out-Null
    if ((Get-ScheduledTask -TaskName $taskName).State -ne 'Running') {
        Start-ScheduledTask -TaskName $taskName
    }
    $null = Wait-Gateway
    throw $failure
}
