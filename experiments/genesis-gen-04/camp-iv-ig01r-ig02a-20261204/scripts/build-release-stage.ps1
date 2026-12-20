param(
    [Parameter(Mandatory = $true)][string]$Features,
    [Parameter(Mandatory = $true)][string]$Label
)

$ErrorActionPreference = 'Stop'
$root = 'C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-ig01r-ig02a-20261204'
$manifest = Join-Path $root 'diagnostics\Cargo.toml'
$target = 'D:\phoenix-target-overgraph\genesis-ig01r-ig02a-20261204'
$built = Join-Path $target 'release\genesis-ig01-diagnostic.exe'
$stageDir = Join-Path $root 'diagnostics\bin'
$staged = Join-Path $stageDir ("ig02a-{0}.exe" -f $Label)

New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
& cargo.exe build --offline --release --jobs 1 --manifest-path $manifest --target-dir $target --no-default-features --features $Features
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if (-not (Test-Path -LiteralPath $built -PathType Leaf)) { throw "Release binary missing: $built" }
Copy-Item -LiteralPath $built -Destination $staged -Force
$stream = [IO.File]::OpenRead($staged)
$sha = [Security.Cryptography.SHA256]::Create()
try { $hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '').ToLowerInvariant() }
finally { $sha.Dispose(); $stream.Dispose() }
[pscustomobject]@{ label = $Label; features = $Features; path = $staged; sha256 = $hash; bytes = (Get-Item -LiteralPath $staged).Length } |
    ConvertTo-Json -Compress
