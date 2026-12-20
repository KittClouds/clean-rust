param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string] $Question,

    [ValidateSet('agent', 'direct')]
    [string] $Strategy = 'agent'
)

$ErrorActionPreference = 'Stop'
$repo = 'C:\code land\clean-rust'
$manifest = Join-Path $repo 'experiments\lamplight-00\Cargo.toml'
$env:CARGO_TARGET_DIR = 'D:\cargo-targets\lamplight-00'
Set-Location -LiteralPath $repo
cargo run --release --offline --manifest-path $manifest -- --strategy $Strategy -- $Question
