# Negative Data Ledger (`FPI-00-0B2BIII-C-MINADAPT-V01`)

1. **`C-OBS` Does Not Outperform Ordinary `C-PCA` (`Decision B` Unsupported):**
   Across equal `k in {4, 8, 16, 32}`, `C-PCA` captured more disjoint `ALIGN_CHECK` nullspace energy (`87.8%` vs `65.8%` at `k=4`; `98.2%` vs `90.6%` at `k=16`), lowered `ALIGN_CHECK` `M_dev` developmental residual further (`0.1635` vs `0.2701` at `k=4`), and achieved equal or slightly better evaluation proper loss across all `4` panels.
2. **Locked Prospective Candidate `C-PCA_k4` Fails Redundant `20261204 Pop_K` Preservation & Statistical `04 Pop_G` NI Margin:**
   - Although `C-PCA_k4` (`56 B` coeffs) met ALL Resolving point screens on `4/4` panels (`unr_acc -0.74pp to +0.44pp`, `unr_cll +0.0037 to +0.0164` nat vs Full) and formal one-sided `95%` NI on `3/4` Resolving panels (`04 K`, `05 K`, `05 G`), **`20261204 Pop_G` had one-sided `95%` Resolving CLL bound `+0.0248` (`> 0.02`)** (pointwise compatible, NI unresolved).
   - Worse, on **`20261204 Pop_K` Redundant continuation**, `C-PCA_k4` degraded previously determined query loss to **`0.7575` (`det_dH0 = +0.0637 > 0.05` cap, `+0.0409` worse than `Full_Native_P` `0.7166`)**, whereas `C-PCA_k16` (`104 B`) stayed within `+0.0049` vs Full (`det_dH0 = +0.0277 <= 0.05`).
3. **`Vis_Only_k0` (`40 B`, `k=0`) Loses Significant Proper-Loss Calibration:**
   Failed Gate 12 on `ALIGN_CHECK` (`20261204 CLL = +0.0202 > 0.02`) and failed Resolving CLL margins on `20261204 Pop_K` (`+0.0275`) and `Pop_G` (`+0.0219`), ruling out `k=0` execution-only state as lossless for adaptive continuation.
4. **Unrestored Ordinary `LR_SVD_r1/r2` Breaks `H0` (`0.036–0.692` Prob Diff):**
   Low-rank matrix SVD without separate reader-space restoration cannot guarantee immediate execution parity until `r = 4` (`512 B`).
5. **Failed Invocations Logged Transparently (`Gate 19`):**
   `1` failed Gate 19 verifier script attempt (`0.4219 CPU-s`, `detached numpy` error) was automatically billed alongside all `7` succeeded runs in `RESOURCE-LEDGER.jsonl` (`total_cum_cpu_s_all_attempts = 202.3906 / 600.0`).
