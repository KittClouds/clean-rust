#Requires -Version 5.1
<#
.SYNOPSIS
Long-running user-session supervisor for the hash-pinned Live Library gateway candidate.
.DESCRIPTION
Intended for the existing interactive-logon scheduled task. It keeps the task alive while the
gateway runs, so Task Scheduler can restart it after an unexpected exit. It never stops an
unrecognized listener and uses only the existing local V3 token file through binary defaults.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string] $CandidateExe,
    [Parameter(Mandatory = $true)][string] $ExpectedSha256,
    [string] $DataDir = (Join-Path $env:LOCALAPPDATA 'KammiLinkV01'),
    [string] $PublicOrigin = 'https://kammi-link.kittcloudworx.dpdns.org',
    [string] $HybridStoreDir = (Join-Path $env:LOCALAPPDATA 'KammiHybridRuntime\fob01-operational')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$healthUri = 'http://127.0.0.1:4196/health'
$logDir = Join-Path $DataDir 'private-logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$stdout = Join-Path $logDir 'gateway-task.stdout.log'
$stderr = Join-Path $logDir 'gateway-task.stderr.log'
$events = Join-Path $logDir 'gateway-task-runner.log'
function Write-Event([string]$Message) {
    if ((Test-Path -LiteralPath $events -PathType Leaf) -and (Get-Item -LiteralPath $events).Length -gt 256KB) {
        Move-Item -LiteralPath $events -Destination "$events.1" -Force
    }
    Add-Content -LiteralPath $events -Value ("{0:o} {1}" -f [DateTime]::UtcNow, $Message)
}
if (-not (Test-Path -LiteralPath $CandidateExe -PathType Leaf)) { throw "Pinned gateway missing: $CandidateExe" }
if (-not (Test-Path -LiteralPath (Join-Path $HybridStoreDir 'CURRENT.json') -PathType Leaf)) { throw 'Operational hybrid CURRENT.json is missing.' }
$hash = (Get-FileHash -LiteralPath $CandidateExe -Algorithm SHA256).Hash.ToLowerInvariant()
if ($hash -cne $ExpectedSha256.ToLowerInvariant()) { throw "Pinned gateway hash mismatch: $hash" }
$listener = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)
if ($listener.Count -gt 1) { throw 'Multiple processes are listening on the gateway port.' }
if ($listener.Count -eq 1) {
    $listenerPid = [int]$listener[0].OwningProcess
    $owner = Get-CimInstance Win32_Process -Filter "ProcessId=$listenerPid"
    if (-not $owner) { throw "Could not identify the process owning port 4196 ($listenerPid); leaving it untouched." }
    $ownerPath = [string]$owner.ExecutablePath
    $verifiedByHash = $false
    if (-not [string]::IsNullOrWhiteSpace($ownerPath)) {
        if ((Get-FileHash -LiteralPath $ownerPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $hash) {
            throw "Port 4196 is owned by an unrecognized process ($listenerPid); leaving it untouched."
        }
        $verifiedByHash = $true
    } else {
        # A process launched by an elevated rollback can hide its image path from this
        # limited interactive task. In that case require same-account ownership and the
        # exact gateway identity fields before attaching; never stop or replace the listener.
        if ($owner.Name -cne 'kammi-link-gateway.exe') {
            throw "Port 4196 owner has no readable image path and an unexpected process name ($listenerPid); leaving it untouched."
        }
        $ownerAccount = Invoke-CimMethod -InputObject $owner -MethodName GetOwner
        $ownerIdentity = if ($ownerAccount.ReturnValue -eq 0) { "$($ownerAccount.Domain)\$($ownerAccount.User)" } else { '' }
        if ($ownerIdentity -ine "$env:USERDOMAIN\$env:USERNAME") {
            throw "Port 4196 owner image path is unreadable and account does not match this user ($listenerPid); leaving it untouched."
        }
    }
    try { $h = Invoke-RestMethod -Uri $healthUri -TimeoutSec 5 } catch { throw "Pinned process owns the port but health failed: $($_.Exception.Message)" }
    if ($h.status -cne 'ok' -or $h.server -cne 'kammi-link-l0' -or $h.version -cne '0.1.0' -or
        $h.schema -cne 'kammi-link-v01/l0-library' -or $h.public_origin -cne $PublicOrigin -or $h.library_enabled -ne $true) {
        throw 'Port 4196 process did not return the exact expected gateway health identity; leaving it untouched.'
    }
    $proc = Get-Process -Id $listenerPid
    if ($verifiedByHash) {
        Write-Event "supervising existing candidate pid=$listenerPid sha256=$hash path=$ownerPath"
    } else {
        Write-Event "supervising same-account gateway pid=$listenerPid image-path-unavailable-to-limited-task; exact health identity verified; expected_candidate_sha256=$hash"
    }
} else {
    $gatewayArgs = @('--bind', '127.0.0.1:4196', '--data-dir', "`"$DataDir`"", '--public-origin', $PublicOrigin,
        '--enable-hybrid-runtime-exp', '--hybrid-store-dir', "`"$HybridStoreDir`"")
    foreach ($path in @($stdout, $stderr)) {
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $archive = "$path.1"
            Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
            Move-Item -LiteralPath $path -Destination $archive
        }
    }
    $proc = Start-Process -FilePath $CandidateExe -ArgumentList $gatewayArgs -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
    Write-Event "started candidate pid=$($proc.Id) sha256=$hash"
    $ready = $false
    for ($i = 0; $i -lt 360; $i++) {
        if ($proc.HasExited) { Write-Event "startup-exit code=$($proc.ExitCode)"; exit 1 }
        try {
            $h = Invoke-RestMethod -Uri $healthUri -TimeoutSec 2
            $bound = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)
            if ($h.status -ceq 'ok' -and $h.library_enabled -eq $true -and $bound.Count -eq 1 -and $bound[0].OwningProcess -eq $proc.Id) { $ready = $true; break }
        } catch {}
        Start-Sleep -Milliseconds 500
    }
    if (-not $ready) {
        Write-Event "startup-health-timeout pid=$($proc.Id)"
        if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -ErrorAction SilentlyContinue }
        exit 1
    }
    Write-Event "healthy pid=$($proc.Id) indexed_files=$($h.library_indexed_files)"
}
$proc.WaitForExit()
$proc.Refresh()
$code = $null
try { $code = $proc.ExitCode } catch {}
if ($null -eq $code) {
    Write-Event "unexpected-exit pid=$($proc.Id) exit-code-unavailable; reporting failure for Task Scheduler recovery"
    exit 1
}
$code = [int]$code
Write-Event "unexpected-exit pid=$($proc.Id) code=$code; reporting failure for Task Scheduler recovery"
# A clean exit is still unexpected for this daemon; nonzero lets the configured restart policy act.
if ($code -eq 0) { exit 1 }
exit $code
