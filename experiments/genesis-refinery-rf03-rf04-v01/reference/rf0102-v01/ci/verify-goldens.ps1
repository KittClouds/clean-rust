$ErrorActionPreference = 'Stop'

$workspace = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $workspace 'Cargo.toml'
$freezeVerifier = Join-Path $PSScriptRoot 'verify-source-freeze.ps1'

& $freezeVerifier

$profiles = @(
    @{ Name = 'W1-H / IDX-P1'; Features = 'o1_compact,w1_active,idx_p1' },
    @{ Name = 'W1-E / IDX-P1'; Features = 'o1_compact,w1_active,w1_e,idx_p1' }
)

Push-Location $workspace
try {
    foreach ($profile in $profiles) {
        Write-Host "Verifying 7,120 frozen golden checks: $($profile.Name)"
        cargo run --manifest-path $manifest --release --locked --offline `
            --no-default-features --features $profile.Features `
            --bin genesis-golden -- verify
        if ($LASTEXITCODE -ne 0) {
            throw "Golden verification failed for $($profile.Name)"
        }
    }
}
finally {
    Pop-Location
}
