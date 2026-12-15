[CmdletBinding()]
param([Parameter(Mandatory)][string] $BuiltBridge)
$ErrorActionPreference = 'Stop'
$stage = 'C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r06'
$shellSha = '4a95d569dc4ea9e8c24234a37cacbe24030c5540a6710f3355ed475cb8c92215'
if ((Get-FileHash -LiteralPath (Join-Path $stage 'phoenix-shell.exe')).Hash -ne $shellSha) {
    throw 'Staged shell identity does not match verified R05.'
}
$releasePath = Join-Path $stage 'release-stage.json'
if (Test-Path -LiteralPath $releasePath) { throw 'The R06 stage is already sealed.' }
Copy-Item -LiteralPath $BuiltBridge -Destination (Join-Path $stage 'phoenix-analysis-bridge.exe')
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Launch-Phoenix-Library-R06.ps1') -Destination $stage
$files = [ordered]@{}
foreach ($relative in @(
    'phoenix-shell.exe',
    'phoenix-analysis-bridge.exe',
    'Launch-Phoenix-Library-R06.ps1',
    'FREEZE-01-SMALL-HYBRID-ARMD\armd.json',
    'FREEZE-01-SMALL-HYBRID-ARMD\assets.json',
    'FREEZE-01-SMALL-HYBRID-ARMD\story-v1.json'
)) {
    $files[$relative]=(Get-FileHash -LiteralPath (Join-Path $stage $relative)).Hash.ToLowerInvariant()
}
$receipt = [ordered]@{
    schema='phoenix.library-shell-release-stage/v1'
    release='R06'
    staged_utc=[DateTime]::UtcNow.ToString('o')
    shell_source_commit='5d16cb29b64428ed6534463deeace2426c3bb335'
    bridge_base_commit='b50d3c78e145d6e8b6cd1c4e848ea4f3bd3c4d8a'
    bridge_source_root=(Join-Path $PSScriptRoot 'source')
    bridge_lock_sha256=(Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'source\rust-native\phoenix\Cargo.lock')).Hash.ToLowerInvariant()
    model='FREEZE-01-SMALL-HYBRID-ARMD'
    model_freeze_manifest_sha256='5dd15235f6759eec3d1fa41c79f084d2fc0b4897b98d39e0cc9dd49b274dd042'
    model_runtime='CUDA B=8; FP16 encoder; FP32 head; rescue; full neural coverage'
    files=$files
}
$receipt | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $releasePath -Encoding utf8
Copy-Item -LiteralPath $releasePath -Destination (Join-Path $PSScriptRoot 'R06-RELEASE-STAGE.json')
Get-Content -LiteralPath $releasePath -Raw
