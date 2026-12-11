[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$stage = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'R06-RELEASE-STAGE.json') -Raw | ConvertFrom-Json
$status = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'R06-CUTOVER.json') -Raw | ConvertFrom-Json
if ($status.status -ne 'succeeded') { throw 'R06 cutover has no success receipt.' }
$manifest = [ordered]@{
    campaign='phoenix-library-shell-parity'
    run_slug='20261210-integrated-r06'
    title='Phoenix Library shell R06 with frozen GLiNER 2.5 Small Arm D'
    summary='The verified R05 shell reopened the existing Library workspace with the R06 analysis bridge. A synthetic run exercised frozen CUDA B8, full neural coverage, deterministic registry rescue, and Phoenix structural, mention and NLI artifact publication.'
    status='succeeded'
    source_sha256=@{
        shell=$stage.files.'phoenix-shell.exe'
        bridge=$stage.files.'phoenix-analysis-bridge.exe'
    }
    config_sha256=@{
        freeze_manifest=$stage.model_freeze_manifest_sha256
        runtime_assets=$stage.files.'FREEZE-01-SMALL-HYBRID-ARMD\assets.json'
    }
    provenance=@{produced_by=@{basis='manifest_declared';label='Codex'};retention='metadata_only'}
    review=@{kind='ai_only';reviewers=@()}
    tags=@('phoenix','library','dynamic-ner','development')
    artifacts=@(
        @{label='R06 release identity';path='R06-RELEASE-STAGE.json';media_type='application/json';artifact_class='receipt'},
        @{label='R06 synthetic analysis smoke';path='R06-SYNTHETIC.json';media_type='application/json';artifact_class='receipt'},
        @{label='R06 workspace cutover';path='R06-CUTOVER.json';media_type='application/json';artifact_class='receipt'}
    )
}
$file = Join-Path $PSScriptRoot 'REGISTER-R06.json'
if (Test-Path -LiteralPath $file) { throw 'Registration manifest already exists.' }
$manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $file -Encoding utf8
$cli = 'C:\Program Files\KammiV3\local-agent-v03\kammi.exe'
& $cli library register --manifest $file
if ($LASTEXITCODE -ne 0) { throw "Library registration exited with $LASTEXITCODE." }
