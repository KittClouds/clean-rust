$ErrorActionPreference='Stop'
$stage=$PSScriptRoot
$exe=Join-Path $stage 'phoenix-shell.exe'
$receipt=Get-Content -Raw -LiteralPath (Join-Path $stage 'release-stage.json') | ConvertFrom-Json
if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -ne $receipt.sha256) {throw 'Phoenix package hash mismatch.'}
$root='C:\phoenix-data\speaker-qa-20260928\shortrun'
$ws=Join-Path $root 'workspace.json'
$scene=Join-Path $root 'scene-publications-v1'
$current=Get-CimInstance Win32_Process -Filter "Name='phoenix-shell.exe'" | Where-Object {$_.CommandLine -like "*$ws*"}
if ($current) {throw "Phoenix already has a process for this workspace. PID $($current.ProcessId)."}
$producer='C:\phoenix-bin\gliner25-bridge-nvme-20260930\phoenix-analysis-bridge.exe'
$ner='C:\phoenix-models\gliner25-bundle-nvme-20260930'
$nli='C:\phoenix-models\modernbert-base-nli-onnx'
$logs=Join-Path $stage 'launches'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
$stamp=[DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
$out=Join-Path $logs "$stamp.out"
$err=Join-Path $logs "$stamp.err"
$arguments="--workspace $ws --scene-publication-root $scene --require-full-scene --producer $producer --ner-model-root $ner --nli-model-root $nli"
$env:PHOENIX_NATIVE_PREWARM_MODELS='0'
$waiting=[Diagnostics.Stopwatch]::StartNew()
$app=Start-Process -FilePath $exe -WorkingDirectory $stage -ArgumentList $arguments -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
while (!(Select-String -LiteralPath $err -Pattern 'PHOENIX_GRAPH_RESIDENCY' -Quiet) -and !$app.HasExited -and $waiting.Elapsed.TotalSeconds -lt 45) {
    Start-Sleep -Milliseconds 100
}
if ($app.HasExited -or !(Select-String -LiteralPath $err -Pattern 'PHOENIX_GRAPH_RESIDENCY' -Quiet)) { throw "Phoenix failed to load its saved graph. Inspect $err." }
[pscustomobject]@{
    process_id=$app.Id
    executable=$exe
    sha256=$receipt.sha256
    workspace=$ws
    arguments=$arguments
    prewarm_models=$false
    stdout=$out
    stderr=$err
    graph_attach_elapsed_ms=$waiting.ElapsedMilliseconds
    workspace_owner=(Select-String -LiteralPath $err -Pattern 'PHOENIX_WORKSPACE_OWNER' | Select-Object -Last 1).Line
    published_scene=(Select-String -LiteralPath $out -Pattern 'PHOENIX_SCENE_PUBLICATION_ACTIVE' | Select-Object -Last 1).Line
} | ConvertTo-Json -Depth 4
