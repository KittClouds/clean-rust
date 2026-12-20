#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
Rolls the permanent gateway back from the Kammi Live Library service to a previous gateway binary.

.DESCRIPTION
Owner-run, elevated. Stops and deletes service KammiLinkGatewayV01, then starts the predecessor
binary (by default the pre-live release build) with the arguments recorded in a cutover receipt.
Library data is untouched: library_index.sqlite is schema-compatible, and the operational hybrid
store keeps serving CURRENT (optionally restore PREVIOUS with -RestorePreviousGeneration, which
uses the existing FOB-01 `rollback-ops` lifecycle). live_library.sqlite is left in place and simply
ignored by older binaries.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string] $CutoverReceipt,
    [string] $ServiceName = 'KammiLinkGatewayV01',
    [switch] $RestorePreviousGeneration,
    [string] $HybridRuntimeExe = 'D:\cargo-targets\kammi-hybrid-runtime\release\kammi-hybrid-runtime.exe'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$r = Get-Content -LiteralPath $CutoverReceipt -Raw | ConvertFrom-Json
$exe = $r.predecessor.exe
$predArgs = $r.predecessor.args
if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Predecessor binary missing: $exe" }
if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $r.predecessor.sha256) { throw 'Predecessor binary hash changed since cutover.' }

$svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if ($svc) {
    if ($svc.Status -ne 'Stopped') { Stop-Service -Name $ServiceName; $svc.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30)) }
    & sc.exe delete $ServiceName | Out-Null
}
if ($RestorePreviousGeneration) {
    if (-not (Test-Path -LiteralPath $HybridRuntimeExe)) { throw "rollback-ops tool missing: $HybridRuntimeExe" }
    & $HybridRuntimeExe rollback-ops
}
$p = Start-Process -FilePath $exe -ArgumentList $predArgs -WindowStyle Hidden -PassThru
for ($i = 0; $i -lt 100; $i++) {
    try {
        $h = Invoke-RestMethod -Uri 'http://127.0.0.1:4196/health' -TimeoutSec 2
        if ($h.status -ceq 'ok') { [ordered]@{ status = 'ROLLED_BACK'; pid = $p.Id; exe = $exe; note = 'Predecessor runs as a user process; re-enable autostart separately if wanted.' } | ConvertTo-Json; return }
    } catch {}
    Start-Sleep -Milliseconds 300
}
throw 'Predecessor did not become healthy.'
