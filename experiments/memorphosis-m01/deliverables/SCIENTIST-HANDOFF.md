# SCIENTIST HANDOFF · MEMORPHOSIS M01 · MONOID Attention

**Campaign:** `memorphosis-m01-seam01-monoid-attention-v01`
**Qualification:** **`HOLD`**
**Workspace:** `C:\code land\clean-rust\experiments\memorphosis-m01` (`memorphosis-m00` untouched)

## 1. Executive Summary
- **Attention Attribution Proven (`BASELINE-RESURRECTION.json`):** M00's 24-CTA `gqa_flash_decode` kernel scaled from `0.83 ms` at `L=64` to **`37.50 ms`** at `L=3584` and **`41.95 ms`** at `L=4096` (`44.91 -> 16.81 tok/s`). Replacing only the 16 attention calls with **MONOID Attention (`A5`)** cuts 16-layer attention at `L=4096` to **`0.98 ms`** (**42.7x**) and lifts end-to-end 27B Graph AR throughput to **`43.31 tok/s`** (**2.58x** at `4K`, and `46.09 tok/s` = **2.66x** at `3584`!).
- **Exact Numerical Parity (`PARITY-RECEIPTS.json`):** `5/5` receipts pass (`max_abs <= 1.49e-6`, `cos >= 0.9999999999992` on `blk.3` raw attention, plus `L=2051` long-context bucketed Graph vs Eager vs M00 fallback agreement).
- **Held-Out Cost Model (`PREDICTION-ATLAS.json`):** Fitted strictly on `L in {128,512,2048} x C in {64,256,1024}`, the physical SM-occupancy + GQA roofline model achieves **10.78%** mean error (max **30.43%**) on unseen `(L, C)` cells vs **63.24%** for simplified `A/P + BP + C`, with **`0.00%` scheduling regret** across `L=256, 3584, 4096, 8192`.
- **Bucketed Graph & Memory Discipline (`GRAPH-INTEGRATION-RECEIPTS.json`):** Lazy bucket captures `[256..8192]` preserve `~0.91 GiB` (`977 MB`) free VRAM at `4224`-cell capacity with `1.51 MiB` `A5` working partial-state footprint (`3.02 MiB` allocated).

## 2. Reproduce All Verification & Benchmarks
```powershell
Set-Location "C:\code land\clean-rust\experiments\memorphosis-m01"
cargo clippy --all-targets -- -D warnings
cargo test --release -- --test-threads=1
cargo run --release -p memorphosis-cli -- monoid-obs --replicates 30
cargo run --release -p memorphosis-cli -- m01-bench --replicates 30
```
