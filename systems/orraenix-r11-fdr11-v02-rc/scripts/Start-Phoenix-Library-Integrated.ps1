[CmdletBinding()]
param([switch]$Proof, [switch]$OpenForRebuild)

$ErrorActionPreference = 'Stop'
$stage = 'C:\phoenix-bin\phoenix-library-shell-integrated-20261203'
$root = 'C:\phoenix-data\phoenix-library-shell-integrated-20261203'
$exe = Join-Path $stage 'phoenix-shell.exe'
$receipt = Get-Content -Raw -LiteralPath (Join-Path $stage 'release-stage.json') | ConvertFrom-Json
$actualHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
if ($actualHash -ne $receipt.sha256) { throw 'Phoenix candidate binary does not match its build receipt.' }
$workspace = Join-Path $root 'workspace-v1.json'
$scene = Join-Path $root 'scene-publications-v1'
$existing = Get-CimInstance Win32_Process -Filter "Name='phoenix-shell.exe'" |
    Where-Object { $_.CommandLine -like "*$workspace*" }
if ($existing) { throw "This candidate workspace is already open (PID $($existing.ProcessId))." }
$producer = 'C:\phoenix-bin\gliner25-bridge-nvme-20260930\phoenix-analysis-bridge.exe'
$ner = 'C:\phoenix-models\gliner25-bundle-nvme-20260930'
$nli = 'C:\phoenix-models\modernbert-base-nli-onnx'
$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
$outPath = Join-Path $root "phoenix-$stamp.out.log"
$errPath = Join-Path $root "phoenix-$stamp.err.log"
$previousWarm = $env:PHOENIX_NATIVE_PREWARM_MODELS
$previousProof = $env:PHOENIX_READER_GLOW_PROOF
try {
    $env:PHOENIX_NATIVE_PREWARM_MODELS = '0'
    $env:PHOENIX_READER_GLOW_PROOF = if ($Proof) { '1' } else { $null }
    $arguments = @(
        '--workspace', ('"{0}"' -f $workspace),
        '--scene-publication-root', ('"{0}"' -f $scene),
        '--producer', ('"{0}"' -f $producer),
        '--ner-model-root', ('"{0}"' -f $ner),
        '--nli-model-root', ('"{0}"' -f $nli)
    )
    if (!$OpenForRebuild) { $arguments += '--require-full-scene' }
    $app = Start-Process -FilePath $exe -ArgumentList $arguments -WorkingDirectory $stage -WindowStyle Normal `
        -RedirectStandardOutput $outPath -RedirectStandardError $errPath -PassThru
} finally {
    $env:PHOENIX_NATIVE_PREWARM_MODELS = $previousWarm
    $env:PHOENIX_READER_GLOW_PROOF = $previousProof
}
$elapsed = [Diagnostics.Stopwatch]::StartNew()
while ($elapsed.Elapsed.TotalSeconds -lt 35) {
    $app.Refresh()
    if ($app.HasExited) { throw "Phoenix exited with code $($app.ExitCode). See $errPath" }
    if ($OpenForRebuild -and $app.MainWindowHandle -ne 0) { break }
    if (Select-String -LiteralPath $errPath -Pattern 'PHOENIX_GRAPH_RESIDENCY' -Quiet) { break }
    Start-Sleep -Milliseconds 250
}
if (!$OpenForRebuild -and !(Select-String -LiteralPath $errPath -Pattern 'PHOENIX_GRAPH_RESIDENCY' -Quiet)) {
    throw "The candidate did not attach its saved graph before the startup deadline. See $errPath"
}
[pscustomobject]@{
    pid = $app.Id
    executable = $exe
    sha256 = $actualHash
    workspace = $workspace
    stdout = $outPath
    stderr = $errPath
    scene = (Select-String -LiteralPath $outPath -Pattern 'PHOENIX_SCENE_PUBLICATION_ACTIVE' | Select-Object -Last 1).Line
} | ConvertTo-Json -Compress
