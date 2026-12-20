# Reproducible Build & Execution Guide (`DV-RV-01`)

## Prerequisites
- Native Rust toolchain (`rustc`/`cargo`, zero external crate dependencies)
- Python 3 (stdlib only, for `instruments/independent_dv7_verify.py` and `instruments/audit_wm01a_consumer_authority.py`)
- Read-only parent data & generation artifacts on C: and D: (`DV7-FROZEN-GENERATION.dv7cap`, `frozen_gen_k3_v1.bin`, `Linguistic-Atlas`, `DV-BANKV2-00`)

## Commands
```powershell
cd "C:\code land\clean-rust\experiments\discovery-virus-dv-rv-01-deterministic-rendezvous-v01"

# 1. Verify tests & independent clean-room verification
cargo test --release --lib
cargo test --release --bin dvrv01_run
python instruments\independent_dv7_verify.py

# 2. Smoke check operational + diagnostic engine (< 1s)
cargo run --release --bin dvrv01_run -- --smoke

# 3. Full RV5 3x5x30 interleaved benchmarks, alloc profiling, & DVRVGEN2 emission
cargo run --release --bin dvrv01_run -- --full

# 4. Run WM-01A W0.4 -> W1 -> W2 continuation (zero DA-FRESH access)
python instruments\audit_wm01a_consumer_authority.py
cargo run --release --bin wm01a_rv01_run
```
