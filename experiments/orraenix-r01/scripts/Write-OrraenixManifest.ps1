param(
    [Parameter(Mandatory)][string]$PhoenixRoot,
    [Parameter(Mandatory)][string]$ShellExecutable,
    [Parameter(Mandatory)][string]$WorkspaceExecutable
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$PhoenixRoot = (Resolve-Path -LiteralPath $PhoenixRoot).Path
$parent = (Resolve-Path -LiteralPath (Join-Path $root '../orraea-grand-foundation-v01')).Path
$manifestName = 'PHOENIX-R07-SOURCE-AND-DEPENDENCY-MANIFEST.json'
function Describe-File($path) {
    $file = Get-Item -LiteralPath $path
    [ordered]@{ bytes = $file.Length; sha256 = (Get-FileHash -LiteralPath $file.FullName).Hash.ToLowerInvariant() }
}
$shellPin = '5d16cb29b64428ed6534463deeace2426c3bb335'
$shellHead = git -C $PhoenixRoot rev-parse HEAD
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$changed = @(git -C $PhoenixRoot diff --name-only "$shellPin..$shellHead")
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$shellFiles = [ordered]@{}
foreach ($path in $changed) {
    $shellFiles[$path] = Describe-File (Join-Path $PhoenixRoot $path)
}
$files = [ordered]@{}
Get-ChildItem -LiteralPath $root -File -Recurse -Force | Sort-Object FullName | ForEach-Object {
    $p = $_.FullName.Substring($root.Length).TrimStart('\','/').Replace('\','/')
    if ($p -ne $manifestName -and $p -notmatch '^target/|^fixtures-local/') {
        $files[$p] = Describe-File $_.FullName
    }
}
$worker = Get-Item -LiteralPath $WorkspaceExecutable
$shell = Get-Item -LiteralPath $ShellExecutable
$parentManifestPath = Join-Path $parent 'docs/ORRAEA-III-SOURCE-AND-DEPENDENCY-MANIFEST.json'
$parentDefinition = Get-Content -Raw -LiteralPath $parentManifestPath | ConvertFrom-Json
$parentVerified = 0
foreach ($row in $parentDefinition.files) {
    $described = Describe-File (Join-Path $parent $row.path)
    if ($described.sha256 -ne $row.sha256 -or $described.bytes -ne $row.bytes) {
        throw "Parent manifest mismatch at $($row.path)"
    }
    $parentVerified++
}
$data = [ordered]@{
    contract = 'orraenix.r01.source-and-dependency-manifest/v1'
    frozen_orraea = '33b9b25012bee01bce04d7a333415584608babe4'
    parent_manifest = Describe-File $parentManifestPath
    parent_cargo_lock = Describe-File (Join-Path $parent 'Cargo.lock')
    parent_manifest_matched_entries = $parentVerified
    frozen_phoenix = $shellPin
    r05_r06_shell_sha256 = '4a95d569dc4ea9e8c24234a37cacbe24030c5540a6710f3355ed475cb8c92215'
    phoenix_successor_commit = $shellHead
    phoenix_successor_cargo_lock = Describe-File (Join-Path $PhoenixRoot 'Cargo.lock')
    phoenix_successor_files = $shellFiles
    phoenix_executable_path = $shell.FullName
    phoenix_executable = Describe-File $shell.FullName
    workspace_executable_path = $worker.FullName
    workspace_executable = Describe-File $worker.FullName
    workspace_files = $files
}
$data | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $root $manifestName) -Encoding utf8
