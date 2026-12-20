# Local owner session. ChatGPT retains its own restricted agent principal.
$ErrorActionPreference = "Stop"
$bin = "C:\phoenix-bin\phoenix-r08-unified-v1"
$runtime = "D:\orraenix-workbench-r02"
$homeDir = "D:\phoenix-r08\live"
$env:PHOENIX_R08_RECOVERY_DIR = "$homeDir\recovery"
$env:PHOENIX_HALL_STORE_EXE = "$bin\phoenix_hall_store.exe"
$env:PHOENIX_HALL_LOCAL_OWNER_WRITES = "1"
Remove-Item Env:PHOENIX_HALL_FIXTURE_DATA_DIR -ErrorAction SilentlyContinue
Remove-Item Env:PHOENIX_WINDOW_PROFILE -ErrorAction SilentlyContinue
$env:ORRAENIX_WORKSPACE_EXE = "$runtime\orraenix-workspace.exe"
$env:ORRAENIX_HOST_CONFIG = "$runtime\local-owner.json"
$env:PHOENIX_SHARED_NOTEBOOK = "1"
$profileData = Get-Content -LiteralPath $env:ORRAENIX_HOST_CONFIG -Raw | ConvertFrom-Json
if ($profileData.principal -ne "orraenix-local-owner" -or $profileData.database -ne "\\?\C:\orraenix-data\orraenix.sqlite" -or $profileData.writable -notcontains "notebook") {throw "Unexpected owner profile"}
foreach ($item in (Get-Content "$bin\pins.json" -Raw | ConvertFrom-Json)) {
    if ((Get-FileHash -LiteralPath $item.path).Hash -ne $item.hash) {throw "Changed runtime component $($item.path)"}
}
$scenePubRoot = "$homeDir\scene-publications-v1"
New-Item -ItemType Directory -Path $env:PHOENIX_R08_RECOVERY_DIR -Force | Out-Null
$launchArgs = @('--workspace', "$homeDir\workspace-v1.json")
if (Test-Path -LiteralPath "$scenePubRoot\current.json") {
    $launchArgs += @('--scene-publication-root', $scenePubRoot)
}
$r06Root = "C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r06"
$producer = "$r06Root\phoenix-analysis-bridge.exe"
$nerRoot = "$r06Root\FREEZE-01-SMALL-HYBRID-ARMD"
$nliRoot = "C:\phoenix-models\modernbert-base-nli-onnx"
if ((Test-Path -LiteralPath $producer) -and (Test-Path -LiteralPath $nerRoot) -and (Test-Path -LiteralPath $nliRoot)) {
    $launchArgs += @('--producer', $producer, '--ner-model-root', $nerRoot, '--nli-model-root', $nliRoot)
}
Start-Process -FilePath "$bin\phoenix-library-shell.exe" -ArgumentList $launchArgs -PassThru | Select-Object Id,Path
