$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $root 'workspace\Cargo.toml'
$target = Join-Path $root 'target'

Write-Host "1. Verifying protected predecessor pins..."
$prot = Get-Content -LiteralPath (Join-Path $root 'receipts\CONFLUENCE-PROTECTED-SOURCE-RECEIPT-V01.json') -Raw | ConvertFrom-Json
foreach ($p in $prot.reference_pins) {
    $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $p.path).Hash.ToLowerInvariant()
    if ($h -ne $p.sha256) { throw "Protected reference modified: $($p.path)" }
}
Write-Host "   All $($prot.reference_pins.Count) protected reference pins verified."

Write-Host "2. Running full workspace tests..."
cargo test --manifest-path $manifest --target-dir $target --workspace --jobs 4
if ($LASTEXITCODE -ne 0) { throw "Workspace tests failed" }

Write-Host "3. Running Memory Ascent fault-injection & lifecycle suite..."
cargo test --manifest-path $manifest --target-dir $target -p memory-ascent-adapter --features test-fault-injection --jobs 4
if ($LASTEXITCODE -ne 0) { throw "Adapter fault-injection tests failed" }

Write-Host "4. Confluence Physical Edition V01 verification suite passed."
