<#
.SYNOPSIS
Launches the isolated ORRÆNIX Foundry FDR-11 R2 Candidate (shared `foundry-host-v11.exe`
with OS-native live watcher + live 768-dim Jina GPU + release R2 `phoenix-library-shell.exe`)
without touching live R08 (`C:\phoenix-bin\phoenix-r08-v2-engine`), frozen v01 RC, or live Workbench pins (`D:\orraenix-workbench-r02`).
#>
param(
    [string]$StateDir = "C:\foundry-fdr11-v02-state",
    [switch]$HostOnly
)

$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
$Endpoint = Join-Path $StateDir "foundry-endpoint.json"
$HostBin  = "C:\foundry-fdr11-v02-target\release\foundry-host-v11.exe"
$DeskBin  = "C:\foundry-fdr11-v02-desktop-target\release\phoenix-library-shell.exe"

if (-not (Test-Path $HostBin)) { throw "Missing host binary: $HostBin" }
if (-not $HostOnly -and -not (Test-Path $DeskBin)) { throw "Missing release desktop binary: $DeskBin" }

if (Test-Path $Endpoint) { Remove-Item -Force $Endpoint }

Write-Host "[FDR-11 R2] Starting shared foundry-host-v11.exe (OS-native --watch + live 768-dim Jina + authenticated loopback)..." -ForegroundColor Cyan
$hostProc = Start-Process -FilePath $HostBin -ArgumentList @(
    "--serve", $Endpoint,
    "--state-dir", $StateDir,
    "--experiments-root", "C:\code land\clean-rust\experiments",
    "--watch",
    "--use-live-jina"
) -PassThru -WindowStyle Hidden

$deadline = (Get-Date).AddSeconds(30)
while (-not (Test-Path $Endpoint) -and (Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 100
}
if (-not (Test-Path $Endpoint)) {
    throw "Timed out waiting for $Endpoint"
}
$epInfo = Get-Content $Endpoint -Raw | ConvertFrom-Json
Write-Host "[FDR-11 R2] Shared authority online on $($epInfo.host):$($epInfo.port) (PID $($epInfo.pid), backend=$($epInfo.semantic_backend), dim=$($epInfo.semantic_dimension))" -ForegroundColor Green

if ($HostOnly) {
    Write-Host "[FDR-11 R2] HostOnly mode complete. Endpoint: $Endpoint" -ForegroundColor Yellow
    exit 0
}

$env:FOUNDRY_FDR11_STATE_DIR = $StateDir
$env:FOUNDRY_FDR11_ENDPOINT = $Endpoint
$env:FOUNDRY_FDR11_HOST_BIN = $HostBin
Write-Host "[FDR-11 R2] Launching isolated R2 Release Desktop Candidate ($DeskBin)..." -ForegroundColor Cyan
Start-Process -FilePath $DeskBin -WorkingDirectory "C:\code land\orraenix-r11-fdr11-v02-rc"
Write-Host "[FDR-11 R2] Ready. To test 66-tool MCP R2 against this same host, run:" -ForegroundColor Green
Write-Host "  python -I -B `"C:\code land\clean-rust\experiments\orraenix-foundry-fdr11-v02\workbench-rc\workbench_fdr11_rc.py`" --mode tunnel-equivalent --endpoint `"$Endpoint`""
