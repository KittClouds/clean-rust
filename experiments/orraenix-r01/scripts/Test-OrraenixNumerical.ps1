param(
    [Parameter(Mandatory)][string]$Worker,
    [Parameter(Mandatory)][string]$EmbedDaemon,
    [Parameter(Mandatory)][string]$ModelRoot,
    [Parameter(Mandatory)][string]$OrtDll,
    [Parameter(Mandatory)][string]$RunRoot
)
$ErrorActionPreference = 'Stop'
$Worker = (Resolve-Path -LiteralPath $Worker).Path
$EmbedDaemon = (Resolve-Path -LiteralPath $EmbedDaemon).Path
$ModelRoot = (Resolve-Path -LiteralPath $ModelRoot).Path
$OrtDll = (Resolve-Path -LiteralPath $OrtDll).Path
New-Item -ItemType Directory -Path $RunRoot | Out-Null
$RunRoot = (Resolve-Path -LiteralPath $RunRoot).Path
$pipe = 'orraenix-r01-fixture-' + [guid]::NewGuid().ToString('N')
$out = Join-Path $RunRoot 'embedd.stdout.log'
$err = Join-Path $RunRoot 'embedd.stderr.log'
$modelServer = Start-Process -FilePath $EmbedDaemon -ArgumentList @(
    '--model-root', ('"' + $ModelRoot + '"'), '--ort-dylib', ('"' + $OrtDll + '"'),
    '--dim', '768', '--ep', 'cpu', '--pipe-name', $pipe, '--warm'
) -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
$oldPipe = $env:ORRAENIX_FIXTURE_NUMERICAL_PIPE
try {
    $ready = $false
    for ($i = 0; $i -lt 100; $i++) {
        $modelServer.Refresh()
        if ($modelServer.HasExited) { throw 'The private embedding fixture exited before readiness.' }
        if (Select-String -LiteralPath $out -Pattern 'READY' -Quiet) { $ready = $true; break }
        Start-Sleep -Milliseconds 100
    }
    if (-not $ready) { throw 'The private embedding fixture did not announce readiness within ten seconds.' }
    $env:ORRAENIX_FIXTURE_NUMERICAL_PIPE = $pipe
    $result = python (Join-Path $PSScriptRoot 'scientist_demo.py') $Worker (Join-Path $RunRoot 'fixture')
    if ($LASTEXITCODE -ne 0) { throw 'Numerical scientist walkthrough failed.' }
    $data = $result | ConvertFrom-Json
    foreach ($domain in @('library','notebook')) {
        if (-not ($data.acquisition.$domain.organs | Where-Object { $_.organ -eq 'numerical_plug' -and $_.status -eq 'executed' })) {
            throw 'Numerical acquisition was not executed in both domains.'
        }
    }
    $modelServer.Refresh()
    $data | Add-Member -NotePropertyName numerical_fixture -NotePropertyValue ([ordered]@{
        device = 'cpu'; dimensions = 768; model_root = $ModelRoot
        daemon_sha256 = (Get-FileHash -LiteralPath $EmbedDaemon).Hash.ToLowerInvariant()
        ort_sha256 = (Get-FileHash -LiteralPath $OrtDll).Hash.ToLowerInvariant()
        worker_sha256 = (Get-FileHash -LiteralPath $Worker).Hash.ToLowerInvariant()
        daemon_working_set_bytes = $modelServer.WorkingSet64
        daemon_peak_working_set_bytes = $modelServer.PeakWorkingSet64
    })
    $data | ConvertTo-Json -Depth 24
} finally {
    $env:ORRAENIX_FIXTURE_NUMERICAL_PIPE = $oldPipe
    if (-not $modelServer.HasExited) { $modelServer.Kill(); $modelServer.WaitForExit() }
}
