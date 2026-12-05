# NEGATIVE DATA LEDGER (`Preserved Non-Promoted Findings`)

1. **Gate F Comparison on Primary `E2` (`PASS=False`):** `continuity_capsule` achieves `joint_success=1.0000` vs strongest DEV ordinary `ctx_packed_ridge_fp32` (`1.0000`, `diff=+0.0000`).
2. **`E7` Stress Tier (`2 KiB / 4 KiB`) Inevitable Resource Collapse:** `continuity_capsule` joint success drops to `0.0000` (`coverage=0.4000`) because 5 active packed `fp32` slots (`3,700 B`) exceed `2,048 B` mathematically.
3. **`E3` `ctx_packed_ridge_fp32` Overflow:** Without retain-only map compaction, `ctx_packed_ridge_fp32` reaches only `0.6250` coverage on 8 sequential contexts.
4. **Gate C1/B2/B3 Negative Contrast (`tanh` vs `ReLU` & `opt_reset`):** `opt_reset` alone yields only `0.50990` vs `native` `0.50990` on ReLU Age 500; random unit renewal damages prior function (`old_drift=0.00176`).
5. **Stage D1 / D2 Rank-vs-Distance & Consolidation Trade-Off:** `gbc_only` has `0.00` overlap/retraction coverage; `bounded_fifo_records` drops to `0.00` once oldest IDs roll off.
6. **`C3` Rotated Correlated Dense Shift vs Block-Selective:** Known coordinate block cues cannot isolate rotated latent directions without an explicit orthogonal basis cue.
