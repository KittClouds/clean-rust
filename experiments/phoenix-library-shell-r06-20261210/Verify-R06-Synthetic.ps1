[CmdletBinding()]
param([Parameter(Mandatory)][string] $Stage)
$ErrorActionPreference = 'Stop'
$bridge = Join-Path $Stage 'phoenix-analysis-bridge.exe'
$profile = Join-Path $Stage 'FREEZE-01-SMALL-HYBRID-ARMD'
$nli = 'C:\phoenix-models\modernbert-base-nli-onnx'
$probe = Join-Path $PSScriptRoot ('synthetic-probe-' + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ'))
New-Item -ItemType Directory -Path $probe | Out-Null
$request = Join-Path $probe 'request.pnaa'
$output = Join-Path $probe 'analysis.pnaa'
$structure = Join-Path $probe 'structure.pnss'
$coordinator = Join-Path $probe 'producer.pnpc'
$registry = Join-Path $probe 'entity-registry-v1.json'
$log = Join-Path $probe 'producer.stderr.log'
$outputLog = Join-Path $probe 'producer.stdout.log'
$previous = $env:PHOENIX_R06_RESCUE_REGISTRY
try {
    @{revision=1; entities=@(
        @{label='Xyloquartz'; kind='character'; ner_mention_count=1},
        @{label='The'; kind='concept'; ner_mention_count=1}
    )} | ConvertTo-Json -Depth 4 | Set-Content $registry -Encoding utf8
    $env:PHOENIX_R06_RESCUE_REGISTRY = $registry
    & $bridge 'make-r06-probe-request' $profile $nli $request
    if ($LASTEXITCODE -ne 0) { throw 'R06 synthetic request generation failed' }
    @("ANALYZE`t$request`t$output`t$structure`t$coordinator",'SHUTDOWN') |
        & $bridge 'serve' $profile $nli 2> $log > $outputLog
    if ($LASTEXITCODE -ne 0) { throw "R06 bridge exited with $LASTEXITCODE. See $log" }
    $control = @(Get-Content -LiteralPath $outputLog)
    if ($control.Count -ne 3 -or $control[0] -notmatch '^PHOENIX_CONTROL\tREADY\t' -or
        $control[1] -ne "PHOENIX_CONTROL`tDONE" -or $control[2] -ne "PHOENIX_CONTROL`tBYE") {
        throw "R06 resident bridge contract failed. See $outputLog and $log"
    }
    foreach ($path in @($output,$structure,$coordinator)) {
        if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "R06 did not publish $path" }
    }
    $armd = (Select-String -LiteralPath $log -Pattern 'PHOENIX_R06_ARMD' | Select-Object -Last 1).Line
    if ($armd -notmatch 'registry_revision=1 registry_surfaces=2 windows_neural=(\d+) windows_total=\1 rescued=[1-9]\d* mentions=[1-9]\d*') {
        throw "R06 did not demonstrate neural coverage and a deterministic rescue. See $log"
    }
    $published = (Select-String -LiteralPath $log -Pattern 'PHOENIX_ANALYSIS_PUBLISHED' | Select-Object -Last 1).Line
    if ($published -notmatch 'mentions=[1-9]\d* nli=[1-9]\d*') {
        throw "R06 did not publish mentions and NLI results. See $log"
    }
    [pscustomobject]@{
        status='passed'
        fixture='synthetic UTF-8 document'
        bridge_sha256=(Get-FileHash -LiteralPath $bridge).Hash.ToLowerInvariant()
        assets_sha256=(Get-FileHash -LiteralPath (Join-Path $profile 'assets.json')).Hash.ToLowerInvariant()
        model=$armd
        publication=($published -replace 'path=.+? hash=', 'hash=')
        sha256=(Get-FileHash -LiteralPath $output).Hash.ToLowerInvariant()
    } | ConvertTo-Json
} finally {
    $env:PHOENIX_R06_RESCUE_REGISTRY = $previous
}
