#Requires -Version 5.1
<#
.SYNOPSIS
Starts the Kammi Link V01 Milestone L0 Connector Gateway on 127.0.0.1:4196 (isolated from Kammi V3 Custody V02 ports 4193/4194).
#>
[CmdletBinding()]
param(
    [string]$Bind = "127.0.0.1:4196",
    [string]$DataDir = (Join-Path $env:LOCALAPPDATA "KammiLinkV01"),
    [string]$PublicOrigin = "https://kammi-link.kittcloudworx.dpdns.org",
    [switch]$EnableHybridRuntimeExp,
    [string]$HybridStoreDir = "",
    [string]$PagerSourceScopes = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$gatewayExe = 'D:\phoenix-target-overgraph\kammi-pager\release\kammi-link-gateway.exe'
if (-not (Test-Path -LiteralPath $gatewayExe -PathType Leaf)) {
    throw "Release binary missing: $gatewayExe. Run cargo build --release --workspace --offline first."
}

$existing = Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4196 -State Listen -ErrorAction SilentlyContinue
if ($existing) {
    $h = Invoke-RestMethod -Uri 'http://127.0.0.1:4196/health' -TimeoutSec 3
    Write-Output ("ALREADY_RUNNING status={0} origin={1}" -f $h.status, $h.public_origin)
    return
}

$argLine = "--bind `"$Bind`" --data-dir `"$DataDir`" --public-origin `"$PublicOrigin`""
if (-not [string]::IsNullOrWhiteSpace($PagerSourceScopes)) {
    if (-not (Test-Path -LiteralPath $PagerSourceScopes -PathType Leaf)) {
        throw "Pager source-scope allowlist not found: $PagerSourceScopes"
    }
    $argLine += " --pager-source-scopes `"$PagerSourceScopes`""
}
if ($EnableHybridRuntimeExp) {
    $argLine += " --enable-hybrid-runtime-exp"
    if (-not [string]::IsNullOrWhiteSpace($HybridStoreDir)) {
        $argLine += " --hybrid-store-dir `"$HybridStoreDir`""
    }
}
$proc = Start-Process -FilePath $gatewayExe -ArgumentList $argLine -WindowStyle Hidden -PassThru

$health = $null
for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Milliseconds 200
    try {
        $health = Invoke-RestMethod -Uri ("http://{0}/health" -f $Bind) -TimeoutSec 2
        if ($health.status -ceq 'ok' -or $health.status -ceq 'paused') { break }
    } catch {}
}
if ($null -eq $health) {
    throw "kammi-link-gateway failed to respond on http://$Bind/health"
}

Write-Output ("GATEWAY_STARTED pid={0} status={1} origin={2} data_dir={3}" -f $proc.Id, $health.status, $health.public_origin, $DataDir)
Write-Output ("SECRETS_DIR={0} (tokens and owner_authorize.pin stored locally; never logged)" -f (Join-Path $DataDir 'secrets'))
