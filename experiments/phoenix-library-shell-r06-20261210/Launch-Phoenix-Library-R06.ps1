[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$stage = $PSScriptRoot
$release = Get-Content -Raw -LiteralPath (Join-Path $stage 'release-stage.json') | ConvertFrom-Json
$root = 'C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05'
$workspace = Join-Path $root 'workspace-v1.json'
$scene = Join-Path $root 'scene-publications-v1'
$exe = Join-Path $stage 'phoenix-shell.exe'
$bridge = Join-Path $stage 'phoenix-analysis-bridge.exe'
$profile = Join-Path $stage 'FREEZE-01-SMALL-HYBRID-ARMD'
$nli = 'C:\phoenix-models\modernbert-base-nli-onnx'
foreach ($file in $release.files.PSObject.Properties) {
    $path = Join-Path $stage $file.Name
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $file.Value) {
        throw "R06 staged file does not match its release receipt: $path"
    }
}
if (Get-CimInstance Win32_Process -Filter "Name='phoenix-shell.exe'" |
    Where-Object { $_.CommandLine -like "*$workspace*" }) {
    throw 'The Library workspace is already open. Close that window before launching R06.'
}

$logRoot = Join-Path $root 'r06-launch-logs'
New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
$outPath = Join-Path $logRoot "$stamp.out.log"
$errPath = Join-Path $logRoot "$stamp.err.log"
$previousRegistry = $env:PHOENIX_R06_RESCUE_REGISTRY
$previousWarm = $env:PHOENIX_NATIVE_PREWARM_MODELS
try {
    $env:PHOENIX_R06_RESCUE_REGISTRY = Join-Path $root 'entity-registry-v1.json'
    $env:PHOENIX_NATIVE_PREWARM_MODELS = '0'
    $arguments = @(
        '--workspace', ('"{0}"' -f $workspace),
        '--scene-publication-root', ('"{0}"' -f $scene),
        '--producer', ('"{0}"' -f $bridge),
        '--ner-model-root', ('"{0}"' -f $profile),
        '--nli-model-root', ('"{0}"' -f $nli),
        '--require-full-scene'
    )
    $app = Start-Process -FilePath $exe -ArgumentList $arguments -WorkingDirectory $stage -WindowStyle Normal `
        -RedirectStandardOutput $outPath -RedirectStandardError $errPath -PassThru
} finally {
    $env:PHOENIX_R06_RESCUE_REGISTRY = $previousRegistry
    $env:PHOENIX_NATIVE_PREWARM_MODELS = $previousWarm
}
$elapsed = [Diagnostics.Stopwatch]::StartNew()
$graph = $null
while ($elapsed.Elapsed.TotalSeconds -lt 40) {
    $app.Refresh()
    if ($app.HasExited) { throw "R06 exited with code $($app.ExitCode). See $errPath" }
    $graph = Select-String -LiteralPath $errPath -Pattern 'PHOENIX_GRAPH_RESIDENCY' | Select-Object -Last 1
    if ($app.MainWindowHandle -ne 0 -and $graph) { break }
    Start-Sleep -Milliseconds 250
}
if (!$graph -or $app.MainWindowHandle -eq 0) {
    throw "R06 did not open its saved graph and window before the startup deadline. See $errPath"
}
[pscustomobject]@{
    release = 'R06'
    pid = $app.Id
    executable = $exe
    producer = $bridge
    default_profile = 'FREEZE-01-SMALL-HYBRID-ARMD'
    workspace = $workspace
    stdout = $outPath
    stderr = $errPath
    graph_residency = $graph.Line
} | ConvertTo-Json -Compress
