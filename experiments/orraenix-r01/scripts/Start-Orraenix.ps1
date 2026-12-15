param(
    [Parameter(Mandatory)][string]$Shell,
    [Parameter(Mandatory)][string]$WorkspaceExecutable,
    [Parameter(Mandatory)][string]$FixtureRoot,
    [switch]$Smoke
)
$ErrorActionPreference = 'Stop'
$WorkspaceExecutable = (Resolve-Path -LiteralPath $WorkspaceExecutable).Path
$Shell = (Resolve-Path -LiteralPath $Shell).Path
if (-not (Test-Path -LiteralPath $FixtureRoot)) {
    & $WorkspaceExecutable fixture $FixtureRoot
    if ($LASTEXITCODE -ne 0) { throw 'Fixture construction failed' }
}
$FixtureRoot = (Resolve-Path -LiteralPath $FixtureRoot).Path
$env:ORRAENIX_WORKSPACE_EXE = $WorkspaceExecutable
$env:ORRAENIX_HOST_CONFIG = Join-Path $FixtureRoot 'phoenix-host.json'
$env:ORRAENIX_ORIENTATION = 'alignment-orientation'
$env:ORRAENIX_PROJECT = 'alignment'
if ($Smoke) {
    & $Shell --orraenix-workbench-smoke
} else {
    $surface = Join-Path $FixtureRoot 'phoenix-workspace'
    New-Item -ItemType Directory -Force -Path $surface | Out-Null
    & $Shell --workspace (Join-Path $surface 'workspace-v1.json')
}
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
