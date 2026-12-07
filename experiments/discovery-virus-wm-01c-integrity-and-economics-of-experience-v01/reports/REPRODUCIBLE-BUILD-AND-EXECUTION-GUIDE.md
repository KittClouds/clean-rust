# Reproducible Build & Execution Guide (`DV-WM-01C`)

## 1. Prerequisites & Immutable Assets
- Rust toolchain (`rustc` / `cargo` 2021 edition; zero external crates).
- Pinned generation: `D:\Kinetic-Kammi\Research-Banks\DV-RV-01\frozen_rendezvous_gen_v2.bin` (`877,755` B, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`).
- Authorized Linguistic Atlas discourse views (`DA-REG 326`, `DA-SELECT 160` clean, overlay `490` components) and `docs/shortrun.md` (`159,398` B, SHA-256 `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3`).
- Use an isolated `CARGO_TARGET_DIR` (e.g., `D:\Kinetic-Kammi\Research-Banks\DV-WM-01C\target_c7`) and never run parallel builds in the same target directory.

## 2. Stage-by-Stage Execution Order
```powershell
Set-Location "C:\code land\clean-rust\experiments\discovery-virus-wm-01c-integrity-and-economics-of-experience-v01"
$env:CARGO_TARGET_DIR = "D:\Kinetic-Kammi\Research-Banks\DV-WM-01C\target_c7"

# Stage C0 & C0-B: Reconciliation + Strict Causal Prefix Audit
cargo run --release --bin wm01c_c0_reconcile

# Stage C1 & C1-B: Zero-Copy Demand-Driven Index & Parity
cargo run --release --bin wm01c_c1_demand

# Stage C2: Experience Integrity & Bounded Corruption Frontier
cargo run --release --bin wm01c_c2_integrity

# Stages C3-C5: Attention Controller, RG Factorial, C4, Matched Pareto
cargo run --release --bin wm01c_c3_c5_run

# Stage C6: Multi-Process Physical Economics Benchmark (24 workloads x 10 arms x 3 child procs)
cargo run --release --bin wm01c_c6_bench

# Test Sweep + Stage C7 Independent Verification (ALWAYS run wm01c_c7_verify LAST!)
cargo test --lib
cargo test --test wm01c_negative_controls
cargo run --release --bin wm01c_c7_verify -- --lib-tests 97/97 --integ-tests 8/8
```

## 3. Important Operational Caveat
`cargo test --lib` includes inherited DV-RV-01 Wave 2 test `verification::tests::wave2_complete_verification_generates_all_receipts_and_report`, which overwrites `receipts/NEGATIVE-CONTROL-RECEIPT.json` and `receipts/INDEPENDENT-VERIFICATION-RECEIPT.json`. Always execute `cargo run --release --bin wm01c_c7_verify` **after** `cargo test --lib`.
