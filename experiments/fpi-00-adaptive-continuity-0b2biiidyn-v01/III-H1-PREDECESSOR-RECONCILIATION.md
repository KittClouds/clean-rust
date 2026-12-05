# III-H1 Predecessor Reconciliation (`Gate 00`)

Before executing Stage `III-DYN`, all 7 predecessor review items flagged on `FPI-00-0B2BIII-H1-CONTINUATION-V01` were audited and reconciled cleanly (see machine receipt in [gate00_reconcile.json](file:///D:/codex-runs/fpi-00-adaptive-continuity-0b2biiidyn-v01/gate00_reconcile.json)).

## Summary of 7 Reconciled Audit Items

| # | Audit Item | Finding & Reconciliation |
|---|---|---|
| 1-2 | BLAS threadpool breach in `III-H1` (`54.41 CPU-s / 9.11 wall-s` initial; `134.19 CPU-s / 20.77 wall-s` Gates 01-04) | Root-caused to `run_h1_gates01_04_observability.py` importing `numpy` (line 18) BEFORE importing `h1_core` (line 24), initializing OpenBLAS multi-threading before `OPENBLAS_NUM_THREADS=2` took effect. Gates 08-12 (`1.52x`) and 13-19 (`1.19x`) obeyed `torch.set_num_threads(2)`. Fixed across ALL `III-DYN` scripts via pre-import `dyn_core` + runtime thread audit (`1.18x` verified at Gate 00). |
| 3 | Observability rank under identical absolute threshold `tol = 1e-4` (`O` vs `ON`) | Under identical absolute cutoff `1e-4 * sigma_0(O)` (`0.006483` for `20261204`, `0.006480` for `20261205`), orthogonal projection strictly satisfies `sigma_i(ON) <= sigma_i(O)` for all `256` modes: **`20261204` gives `rank(O) = 203`, `rank(ON) = 194`** (`sigma_0: 64.832 -> 5.787`); **`20261205` gives `rank(O) = 196`, `rank(ON) = 186`** (`sigma_0: 64.800 -> 4.736`). Prior `246` reflected self-relative normalization (`1e-4 * sigma_0(ON)`). |
| 4 | Verifier `FP64` vs `FP32` B4 probability diff (`3.64e-12`) | Confirmed `3.638e-12` arose purely from `FP32` payload cast rounding on `20261205 -> 20261204 Pop_K`; exact `FP64` raw max diffs are `1.05e-15` to `1.19e-15`. |
| 5 | Fixture ordering (`F11: 0.05 -> 0.005`, `W1: 1.0 -> 1e-4`) | File mtimes confirm `F11` corrected prior to Gates 05-19; `W1` was an initial-setup fix in Gate 20 verifier prior to acceptance without altering arm runs. |
| 6 | Raw episode means vs rule-cluster bootstrap means | Explicitly separated in all `III-DYN` tables because `Pop_G_85` has unequal episodes per rule cluster (`26` transformed / `27` original). |
| 7 | Same-host nullspace CLL benefit scope | `3/4` same-host panels (`04 K, 04 G, 05 K`) exclude `0`; `05 G` (`-0.0118 [-0.0312, +0.0091]`) remained inconclusive. |
