# Dynamical Bridge Lifecycle & Resource Frontier

Full compute, RAM, and BLAS/Torch threadpool compliance is logged per phase in [RESOURCE-LEDGER.jsonl](file:///c:/code land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiidyn-v01/RESOURCE-LEDGER.jsonl) and independently audited in [INDEPENDENT-VERIFIER-RECEIPTS.json](file:///c:/code land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiidyn-v01/INDEPENDENT-VERIFIER-RECEIPTS.json).

## 1. Phase-by-Phase Billed Accounting

| Stage / Phase | Cum CPU-s | Torch Threads | Max Inc RSS (MiB) | Min Avail RAM (MiB) | Compliant |
|---|---:|---:|---:|---:|---|
| `Gate00_III_H1_Reconciliation` (`eff_threads = 1.18`) | `0.4062` | `2` | `120.2969` | `9464.13` | YES |
| `Gates01_05_Anatomy_Calibration` | `3.2500` | `2` | `389.8789` | `8009.54` | YES |
| `Gates06_07_ALIGN_CHECK_Qualify` | `14.4531` | `2` | `246.3203` | `8740.16` | YES |
| `Gates08_15_CrossSeed_Dual_Eval` | `118.0937` | `2` | `297.3242` | `7841.60` | YES |
| `Gate16_Independent_Verifier` | `130.2343` | `2` | `308.2773` | `8622.93` | YES |

- **Total Billed CPU:** **`130.2343 / 600.0` CPU-s** (`21.7%` of ceiling), leaving `469.77 CPU-s` unused margin.
- **Peak Incremental RSS:** `389.88 MiB` (`< 2,048 MiB` limit); **Minimum Available RAM:** `7,841.60 MiB` (`>= 2,048 MiB` floor).
- **Exact GF(3) Baseline:** `0.1406 CPU-s` on `Pop_K_Canon_216` (`1.0000` resolving acc, `0.0000` regret) and `0.0625 CPU-s` on `Pop_G_Coord_85` with `30` bytes of exact RREF state vs `256`-dim neural matrix updates.
