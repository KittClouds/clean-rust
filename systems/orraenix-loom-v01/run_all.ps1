$ErrorActionPreference = "Stop"
Set-Location "C:\code land\orraenix-loom-v01"

Write-Host "1. Building & running Cargo tests (offline, jobs=4)..."
cargo test --workspace --release --offline
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "2. Building release binaries..."
cargo build --workspace --release --offline
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "3. Verifying LOOM-00..07 isolated gates..."
cargo run -p loom-contracts --bin loom00_audit --release --offline
python "C:\code land\orraenix-loom-v01\python\build_loom01_corpus.py"
cargo run -p loom-harness --bin loom01_baseline --release --offline
cargo run -p loom-harness --bin loom02_eval --release --offline
cargo run -p loom-harness --bin loom03_verify --release --offline
python "C:\code land\orraenix-loom-v01\python\verify_loom04.py"
cargo run -p loom-harness --bin loom05_verify --release --offline
cargo run -p loom-harness --bin loom06_verify --release --offline
cargo run -p loom-harness --bin loom07_verify --release --offline
python "C:\code land\orraenix-loom-v01\python\verify_loom07_staging.py"
Write-Host "All isolated LOOM-00..07 verification gates passed cleanly!"
