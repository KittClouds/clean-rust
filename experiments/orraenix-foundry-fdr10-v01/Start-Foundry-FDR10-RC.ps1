param(
    [switch]$DaemonOnly
)

$ErrorActionPreference = 'Stop'
$stateDir = 'C:\foundry-fdr10-state'
$endpoint = Join-Path $stateDir 'foundry-endpoint.json'
$hostBin = 'C:\foundry-fdr10-target\release\foundry-host.exe'
$desktopBin = 'C:\foundry-fdr10-desktop-target\debug\phoenix-library-shell.exe'
$workspace = 'D:\phoenix-r08\workspace\workspace-v1.json'

if (!(Test-Path $hostBin)) { throw "Missing foundry-host.exe: $hostBin" }
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null

# Start ONE shared foundry-host daemon if not already listening
if (!(Test-Path $endpoint)) {
    Start-Process -FilePath $hostBin -ArgumentList @('--serve', $endpoint) -WindowStyle Hidden
    for ($i = 0; $i -lt 100 -and !(Test-Path $endpoint); $i++) { Start-Sleep -Milliseconds 100 }
}

$env:FOUNDRY_FDR10_ENDPOINT = $endpoint
$env:FOUNDRY_FDR10_HOST_BIN = $hostBin
Write-Output "Shared Foundry host ready: $endpoint"

if (!$DaemonOnly) {
    if (!(Test-Path $desktopBin)) { throw "Missing R10 desktop candidate: $desktopBin" }
    Start-Process -FilePath $desktopBin -ArgumentList @('--workspace', $workspace)
    Write-Output "Launched isolated FDR-10 desktop candidate: $desktopBin"
}
