# Reproducible Build & Execution Guide (`DV-WM-01D`)

All binaries compile single-threaded CPU-only from `C:\code land\clean-rust\experiments\discovery-virus-wm-01d-learning-to-exercise-experience-v01`.

```powershell
# 1. Stage D0: Parent reconciliation & 24-workload replay
cargo run --release --bin wm01d_d0_reconcile

# 2. Stage D1: Partition authority, connected-component closure, 5-fold splits
python instruments\stage_d1_authority.py

# 3. Stage D1-B: Opportunity & residual accessibility atlas
cargo run --release --bin wm01d_d1_opportunity

# 4. Stages D2-D5: Fit L1..L4 on DA-ACQ (475) / DA-CAL (163) & export wm01d_cand.wm01dgen
cargo run --release --bin wm01d_d2_d5_run

# 5. Stages D6 & D7: Composition, corruptions, pre-SELECT freeze, DA-SELECT (160) single-pass & 24-workload benchmark (SOLO)
cargo run --release --bin wm01d_d6_d7_frontier

# 6. Stage D8: Causal/zero-evid rescue verification & 58 negative controls receipt
cargo run --release --bin wm01d_d8_verify
cargo test --release --test wm01d_negative_controls
cargo test --release --lib
```

## Latest Observed Test & Run Verification
- `wm01d_d8_verify`: Exit `0` (`LC11_fixed=0`, `LC13_mem_fixed=0`, `LC14=0`, `LC15_space_fixed=0`, `SEL_CAU_FIXED=34.843%`, `58/58` controls `PASS`).
- `cargo test --release --test wm01d_negative_controls`: **`4/4` passed (`0 failed`) in `1.06s`**.
- `cargo test --release --lib`: **`97/97` passed (`0 failed`) in `4.19s`**.
