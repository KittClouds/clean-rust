#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$GatewaySha256,
    [string]$GatewayExe = 'D:\phoenix-target-overgraph\kammi-gateway-queue-repair\release\kammi-link-gateway.exe',
    [switch]$CheckOnly
)

$ErrorActionPreference = 'Stop'
$gateway = Join-Path $PSScriptRoot 'Restart-KammiLiveLibraryGatewayCandidate-v01.ps1'
$infra = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$root = Join-Path $infra 'kammi-v3-worker-route-v01\scripts\Enable-KammiV3ExperimentsRoot-v02.ps1'
$failures = @()
try {
    & $root -CheckOnly:$CheckOnly | ConvertTo-Json -Compress
} catch {
    $failures += 'Experiments folder: ' + $_.Exception.Message
}
try {
    & $gateway -CandidateExe $GatewayExe -ExpectedSha256 $GatewaySha256 -CheckOnly:$CheckOnly |
        ConvertTo-Json -Compress
} catch {
    $failures += 'Gateway queue: ' + $_.Exception.Message
}
if ($failures.Count) { throw ($failures -join [Environment]::NewLine) }
