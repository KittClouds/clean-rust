#Requires -Version 5.1
<#
.SYNOPSIS
Starts the already-qualified Live Library gateway candidate as a hidden user process.
.DESCRIPTION
This is a recovery bridge until the separately approved Windows-service cutover. It never
stops an existing process, is restricted to loopback, verifies the exact release hash, and
writes bounded local diagnostics. The token is referenced only through its existing file path.
#>
[CmdletBinding()]
param(
    [switch] $CheckOnly,
    [string] $CandidateExe = 'D:\cargo-targets\kammi-live-library-v01\release\kammi-link-gateway.exe',
    [Parameter(Mandatory = $true)][string] $ExpectedSha256,
    [string] $DataDir = (Join-Path $env:LOCALAPPDATA 'KammiLinkV01'),
    [string] $PublicOrigin = 'https://kammi-link.kittcloudworx.dpdns.org',
    [string] $HybridStoreDir = (Join-Path $env:LOCALAPPDATA 'KammiHybridRuntime\fob01-operational')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$healthUri = 'http://127.0.0.1:4196/health'
if (-not (Test-Path -LiteralPath $CandidateExe -PathType Leaf)) { throw "Candidate missing: $CandidateExe" }
if (-not (Test-Path -LiteralPath (Join-Path $HybridStoreDir 'CURRENT.json') -PathType Leaf)) { throw 'Operational hybrid CURRENT.json is missing.' }
$hash = (Get-FileHash -LiteralPath $CandidateExe -Algorithm SHA256).Hash.ToLowerInvariant()
if ($hash -cne $ExpectedSha256.ToLowerInvariant()) { throw "Candidate hash mismatch: $hash" }
$listeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)
if ($listeners.Count -gt 1) { throw 'Unexpected multiple listeners on 127.0.0.1:4196.' }
if ($listeners.Count -eq 1) {
    $pidListening = [int]$listeners[0].OwningProcess
    $owner = Get-CimInstance Win32_Process -Filter "ProcessId=$pidListening"
    if ($owner.ExecutablePath -ine $CandidateExe -or (Get-FileHash -LiteralPath $owner.ExecutablePath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $hash) {
        throw "Port 4196 is owned by another executable (PID $pidListening); it was left untouched."
    }
    $h = Invoke-RestMethod -Uri $healthUri -TimeoutSec 5
    if ($h.status -cne 'ok' -or $h.library_enabled -ne $true) { throw 'Candidate already owns the port but is not healthy; it was left untouched.' }
    [ordered]@{ status = 'CANDIDATE_ALREADY_HEALTHY'; pid = $pidListening; sha256 = $hash; public_origin = $PublicOrigin } | ConvertTo-Json
    return
}
$args = @('--bind', '127.0.0.1:4196', '--data-dir', "`"$DataDir`"", '--public-origin', $PublicOrigin,
    '--enable-hybrid-runtime-exp', '--hybrid-store-dir', "`"$HybridStoreDir`"")
$plan = [ordered]@{ status = if ($CheckOnly) { 'PREFLIGHT_PASS' } else { 'READY_TO_START' }; candidate = $CandidateExe; sha256 = $hash; args = $args; bind = '127.0.0.1:4196'; stops_existing_process = $false }
if ($CheckOnly) { $plan | ConvertTo-Json -Depth 4; return }
$logDir = Join-Path $DataDir 'private-logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$stdout = Join-Path $logDir 'gateway-candidate.stdout.log'
$stderr = Join-Path $logDir 'gateway-candidate.stderr.log'
$proc = Start-Process -FilePath $CandidateExe -ArgumentList $args -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
$healthy = $false
try {
    for ($i = 0; $i -lt 360; $i++) {
        if ($proc.HasExited) { throw "Candidate exited early with code $($proc.ExitCode); see $stderr" }
        try {
            $h = Invoke-RestMethod -Uri $healthUri -TimeoutSec 2
            $bound = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue)
            if ($h.status -ceq 'ok' -and $h.library_enabled -eq $true -and $bound.Count -eq 1 -and $bound[0].OwningProcess -eq $proc.Id) {
                $healthy = $true
                break
            }
        } catch {}
        Start-Sleep -Milliseconds 500
    }
    if (-not $healthy) { throw "Candidate did not pass loopback health within 180 seconds; see $stderr" }
    $mcpStatus = $null
    $publicError = $null
    for ($i = 0; $i -lt 12; $i++) {
        try {
            $response = Invoke-WebRequest -UseBasicParsing -Uri 'https://kammi-link.kittcloudworx.dpdns.org/mcp/library/v1' -Method Post `
                -Body '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' -ContentType 'application/json' -TimeoutSec 15
            $mcpStatus = [int]$response.StatusCode
        } catch {
            $publicError = $_.Exception.Message
            if ($_.Exception.Response) { $mcpStatus = [int]$_.Exception.Response.StatusCode }
        }
        if ($mcpStatus -ge 200 -and $mcpStatus -lt 300) { throw 'Protected Library MCP endpoint answered without authentication.' }
        if ($mcpStatus -eq 401) { break }
        Start-Sleep -Seconds 5
    }
    $receiptStatus = if ($mcpStatus -eq 401) { 'LIVE_PUBLIC_ENDPOINT_AUTH_CHALLENGE_VERIFIED' } else { 'LOOPBACK_HEALTHY_PUBLIC_ROUTE_PENDING' }
    $receipt = [ordered]@{ schema = 'kammi-live-library-candidate-start/v1'; status = $receiptStatus; utc = [DateTime]::UtcNow.ToString('o'); pid = $proc.Id; executable = $CandidateExe; sha256 = $hash; health = $h.status; library_enabled = $h.library_enabled; indexed_files = $h.library_indexed_files; public_unauthenticated_mcp_status = $mcpStatus; public_error = $publicError; stdout = $stdout; stderr = $stderr; service_cutover = 'NOT_INSTALLED' }
    $receiptDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'receipts'
    New-Item -ItemType Directory -Force -Path $receiptDir | Out-Null
    $out = Join-Path $receiptDir ("KAMMI-LIVE-LIBRARY-CANDIDATE-START-v01-" + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '.json')
    $receipt | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 -LiteralPath $out
    $receipt | ConvertTo-Json -Depth 5
    "Receipt: $out"
} catch {
    $problem = $_
    if (-not $proc.HasExited -and -not $healthy) { Stop-Process -Id $proc.Id -ErrorAction SilentlyContinue }
    throw $problem
}
