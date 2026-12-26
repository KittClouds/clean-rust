# `SYMBIOGENESIS-a001` — Scientific Synthesis (Phase I: Cellular Computational Recurrence)

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `symbiogenesis-a001` · `a001`
- **Status:** `completed` (`proposed` / **`HOLD`** / `ai_only_self_audit`)
- **Attribution:** Cellular persistent-state / shared-processor separation extracted from *Neural Network of Transformers* (Hamdi & Sasano, 2026-12-24, `alphaXiv:2612.nnt`). Pure integer-only Odin (`0` Transformers, `0` floats, `0` gradients, `0` hardcoded task algorithms). Live donor: `credit/src.crd_clamp`.
- **Verification:** `float=0 do=0 src_div=0 src_mod=0` · `odin test src` **`4/4` (`3.5684ms`)** · Python reference **`PYTHON_REF_OK=True`** (`parity 100% @ L=100`, `adder 100% @ L=20`) · `run1 == run2` SHA-256 `6f0f23fe7aba3f3d52adce2e44e0c630fda75043866168312abd6bc09e4f18f2` (`140` configs, `17.5 s`, `FINAL_RECEIPT_ROOT=0xfc8811e3d871ed06`) · Oracle **`SYM_ORACLE_OK=True`** (`11/11` checks).

## 1. Pre-Committed Prediction Scorecard (`PREDICTIONS.md`)

| ID | Prediction | Verdict | Executed Evidence |
| --- | --- | --- | --- |
| **P1** | Communication helps cross-cell tasks, not scalar parity | **SUPPORTED** | `H0_PARITY`: `MONOLITHIC` **`100.00% / 100.00%`** (`0` msgB) vs `RING` shared `84.28% / 62.50%` (`90,112` msgB). `H3_REVERSAL`: `COMM_DIFF` **`62.45% / 3.12%`** & `COMM_SHARED` `59.33% / 3.12%` vs `INDEPENDENT` `49.71% / 0.39%`. `H1_DELAYED_PARITY`: `COMM_SHARED` **`64.91% / 12.50%`** vs `INDEPENDENT` `52.75% / 0.00%` & `MONOLITHIC` `61.04% / 0.00%`. |
| **P2** | Best geometry matches dependency structure | **SUPPORTED** | **`H5_COMP_BOOLEAN`** (local ring dependency): `RING` crushes **every** other topology across `N=8, 32, 64` — **`82.32%` (`N=8`), `87.15%` (`N=32`), `85.23%` (`N=64`)** vs `62.40–66.69%` for `GRID`/`STAR`/`RANDOM`/`EXPANDER`/`HYPERCUBE` (**`+18.5 to +24.4 pp`**!). On `H4_BOUNDED_SORT` (`N=32, 64`), `HYPERCUBE` leads (`65.23% / 62.27%`) over `RING` (`53.17% / 50.37%`) and `STAR` (`54.52% / 53.06%`). |
| **P3** | Shared reduces law bytes; may constrain specialization | **PARTIAL** | `SHARED` (`8 B` vs `64 B` at `N=8`) won under bounded evolution on `H0_PARITY` (`84.28% vs 62.94%`), `H1_DELAYED_PARITY` (`64.91% vs 56.04%`), and `H6_CHANGING_RULE` (`77.02% vs 51.89%`) because its search space is `8×` smaller. **Reversed** on `H4_BOUNDED_SORT` where positional specialization pays off: `DIFF` **`85.84% / 25.78%`** vs `SHARED` `60.16% / 3.52%`. |
| **P4** | Adaptive edges add overhead and can lose in stationary habitats | **SUPPORTED** | `ADAPTIVE_G` lost on **all 3** tested habitats while adding `+44.5%` to `+73.7%` message bytes: `H3` `58.74% vs 61.87%` (`11,840 vs 8,192 B`), `H5` `63.33% vs 64.21%` (`9,792 vs 6,144 B`), `H6` `49.79% vs 51.89%` (`128,064 vs 73,728 B`). |
| **P5** | Distributed recurrence alone ≠ continual learning | **SUPPORTED** | `H6_CHANGING_RULE` (`Rule A → B`): `MONOLITHIC` `P1=100% → P2=100%`, **`Ret_A = 0.00%`**; `COMM_FIXED_SHARED` `P1=87.53% → P2=77.02%`, **`Ret_A = 23.23%`** (`-64.30 pp` catastrophic forgetting). |
| **P6** | Exact sequence acc << bit acc on approximate laws | **SUPPORTED** | `H5` `RING` `N=64`: `85.23%` bit vs **`3.91%`** exact; `H4` `EXPANDER` `DIFF`: `85.84%` bit vs **`25.78%`** exact; `H3` `EXPANDER` `DIFF`: `62.45%` bit vs **`3.12%`** exact (echoing NNT's `89.7%` vs `2.5%` reversal gap). |
| **P7** | Evidence-driven early stopping saves ops/msgs losslessly | **SUPPORTED** | `H4_BOUNDED_SORT` (`EXPANDER`): `EARLY_STOP` matched `FIXED` identically (`60.16% / 3.52%`) while cutting passes `2,560 → 2,404`, msg bytes `20,480 → 19,232`, and ops `368,640 → 346,176` (`-6.1%`). Minimal savings on `H5` (`-0.2%`). |
| **P8** | Shuffled/delayed comm degrades routing-dependent tasks | **INCONCLUSIVE / PARTIAL** | Under `EXPANDER` `DIFF` at `N=8`, learners fell back to local/approximate heuristics, so `SHUFFLED_COMM` and `DELAYED_COMM` matched `COMM_FIXED_DIFF` within noise (`H3`: `62.11% / 66.31%` vs `62.45%`; `H5`: `59.77% / 61.04%` vs `60.94%`). Clean routing-destruction separation awaits higher-performing `COMM` policies. |

## 2. Standout Unexpected Finding: In-Place `ASYNC` Multiplying Effective Diameter

On `GRID` (`N=8`, `COMM_FIXED_SHARED`), switching strictly from `SYNC` to in-place Gauss-Seidel `ASYNC` — at **identical `msg_bytes = 15,360` and identical `prim_ops = 327,680`** — boosted:
- **`H4_BOUNDED_SORT`:** `64.26% → 79.79%` bit (**`+15.53 pp`**), `2.73% → 13.67%` exact (**`5.0×`**)!
- **`H5_COMP_BOOLEAN`:** `64.21% → 68.02%` bit (**`+3.81 pp`**)!

**Hypothesis for Phase II (not yet confirmed):** In-place sequential sweeps allow multi-hop state propagation inside a single communication pass (possibly aided by sweep order `0..7` aligning with left-shift sorting). Must be tested against **random-order and reverse-order `ASYNC`** before claiming a general update-schedule advantage.

## 3. Graph Scaling Invariants (`N=64`)

| Topology | Edges | Degree | Diameter |
| --- | ---: | ---: | ---: |
| `RING` | 64 | 2 | 32 |
| `GRID` (`8×8` torus) | 128 | 4 | 8 |
| `STAR` | 63 | 1–63 | 2 |
| `RANDOM` (degree-matched) | 128 | 4 | 5 |
| `EXPANDER` (`C(64; 1, 19)`) | 128 | 4 | 6 |
| `HYPERCUBE` (`Q_6`) | 192 | 6 | 6 |

## 4. Stop Boundary Honored

Phase I cellular recurrence is complete. Regenerative hidden memory (`cap-frozen`, `QST3`, `KINTSUGI`) was **not** integrated and remains a separate future Phase II/III commission.
