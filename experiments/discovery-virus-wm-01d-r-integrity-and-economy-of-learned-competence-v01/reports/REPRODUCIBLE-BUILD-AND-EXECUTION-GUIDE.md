# DV-WM-01D-R Reproducible Build & Execution Guide

All commands run from `C:\code land\clean-rust\experiments\discovery-virus-wm-01d-r-integrity-and-economy-of-learned-competence-v01` in release mode on CPU:

```powershell
# 1. Stage R0: Reconcile post-D8 reference & all 14 Phase D audit seams
cargo run --release --bin wm01dr_r0_reconcile

# 2. Stages R1-R3: Native arena parity, R2 calibration/corruption, R3 forks/stopping,
#    emit wm01dr_cand.wm01drgen + STATISTICAL-PRECOMMITMENT + FINAL-POLICY-FREEZE
cargo run --release --bin wm01dr_r1_r3_study

# 3. Stage R4: Verify freeze SHA, single-pass DA-SELECT(160) & DA-REG(326),
#    and solo 28-workload physical benchmark
cargo run --release --bin wm01dr_r4_freeze_eval_bench

# 4. Verify all 62 negative controls and full crate library test suite
cargo test --release --test wm01dr_negative_controls
cargo test --release --lib
```
