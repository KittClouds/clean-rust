# Local owner session. ChatGPT retains its own restricted agent principal.
$ErrorActionPreference = "Stop"
$bin = "C:\phoenix-bin\orraenix-r08-live"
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
$state='D:\orraenix-r08-live\foundry'
$ep="$state\foundry-endpoint.json"
$env:FOUNDRY_SHARED_CLEAN_RUST="$HOME\.codex\worktrees\clean-rust-20261215\clean-rust"
$hostApp="$bin\foundry-shared.exe"
$server=if(Test-Path $ep){Get-Content $ep -Raw | ConvertFrom-Json}
if(!$server -or (Get-Process -Id $server.pid -ErrorAction SilentlyContinue).Path -ne $hostApp){
 if(Test-Path $ep){Move-Item -LiteralPath $ep -Destination "$ep.$([guid]::NewGuid()).old"}
 $proc=Start-Process $hostApp -ArgumentList "--serve $ep --state-dir $state --experiments-root none --watch --use-live-jina" -WindowStyle Hidden -PassThru
 for($i=0;$i -lt 3600 -and !(Test-Path $ep);$i++){if($proc.HasExited){throw "Foundry startup failed"};Start-Sleep -Milliseconds 500}
 $server=Get-Content $ep -Raw | ConvertFrom-Json
 if($server.pid -ne $proc.Id){throw 'Foundry PID mismatch'}
}
if($server.semantic_backend -ne 'live_jina_768_gpu'){throw 'Foundry offline'}
$env:FOUNDRY_FDR11_ENDPOINT=$ep
$env:FOUNDRY_FDR11_STATE_DIR=$state
$env:FOUNDRY_FDR11_HOST_BIN=$hostApp
$reg=Get-Content D:\orraenix-hall-v01\entity-registry-admission.json -Raw | ConvertFrom-Json
if((Get-FileHash $reg.path).Hash -ne $reg.sha256){throw 'Registry pin mismatch'}
$env:PHOENIX_R06_RESCUE_REGISTRY=$reg.path
if(!(Test-Path "$nerRoot\armd.json")){throw 'Missing Arm D manifest'}
$app=Start-Process -FilePath "$bin\phoenix-library-shell.exe" -ArgumentList $launchArgs -PassThru
python -I -B "$bin\window.py" $app.Id title
if($LASTEXITCODE){throw 'Window not verified'}

