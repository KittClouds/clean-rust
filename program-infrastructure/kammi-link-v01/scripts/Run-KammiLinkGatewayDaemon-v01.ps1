#Requires -Version 5.1
<#
.SYNOPSIS
Foreground runner for the permanent Kammi Link V01 Gateway (L0 + Lab Library + Hybrid Runtime Ops) invoked by Windows Scheduled Task KammiLinkGatewayV01.
#>
[CmdletBinding()]
param(
    [string]$Bind = "127.0.0.1:4196",
    [string]$DataDir = (Join-Path $env:LOCALAPPDATA "KammiLinkV01"),
    [string]$PublicOrigin = "https://kammi-link.kittcloudworx.dpdns.org",
    [string]$HybridStoreDir = (Join-Path $env:LOCALAPPDATA "KammiHybridRuntime\fob01-operational")
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$gatewayExe = 'C:\code land\clean-rust\program-infrastructure\kammi-link-v01\target\release\kammi-link-gateway.exe'
if (-not (Test-Path -LiteralPath $gatewayExe -PathType Leaf)) {
    throw "Release binary missing: $gatewayExe"
}
if (-not (Test-Path -LiteralPath (Join-Path $HybridStoreDir 'CURRENT.json') -PathType Leaf)) {
    throw "Hybrid store CURRENT.json missing under $HybridStoreDir"
}

$logDir = Join-Path $DataDir 'private-logs'
$null = New-Item -ItemType Directory -Path $logDir -Force
$stdoutLog = Join-Path $logDir 'gateway-daemon.stdout.log'
$stderrLog = Join-Path $logDir 'gateway-daemon.stderr.log'

$argList = @(
    '--bind', $Bind,
    '--data-dir', "`"$DataDir`"",
    '--public-origin', $PublicOrigin,
    '--enable-hybrid-runtime-exp',
    '--hybrid-store-dir', "`"$HybridStoreDir`""
)

$proc = Start-Process -FilePath $gatewayExe `
    -ArgumentList $argList `
    -WindowStyle Hidden `
    -RedirectStandardOutput $stdoutLog `
    -RedirectStandardError $stderrLog `
    -PassThru `
    -Wait

exit $proc.ExitCode
