$ErrorActionPreference = 'Stop'
$workspace = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$results = Join-Path $workspace 'results'
$target = 'D:\abyss-our-space-gf-01-target'
$env:CARGO_TARGET_DIR = $target

Push-Location $workspace
try {
    cargo test --workspace --locked --offline
    if ($LASTEXITCODE -ne 0) { throw "cargo test failed with exit code $LASTEXITCODE" }

    cargo clippy --workspace --all-targets --locked --offline -- -D warnings
    if ($LASTEXITCODE -ne 0) { throw "cargo clippy failed with exit code $LASTEXITCODE" }

    cargo run --release --package abyss-lab --locked --offline -- all $results
    if ($LASTEXITCODE -ne 0) { throw "abyss-lab failed with exit code $LASTEXITCODE" }

    python (Join-Path $workspace 'tools\verify_exact_dyadic.py') `
        (Join-Path $results 'GF01-EXACT-DYADIC-CONTROLS-V01.json') `
        (Join-Path $results 'GF01-INDEPENDENT-DYADIC-RECEIPT-V01.json')
    if ($LASTEXITCODE -ne 0) { throw "independent dyadic check failed with exit code $LASTEXITCODE" }
}
finally {
    Pop-Location
}
