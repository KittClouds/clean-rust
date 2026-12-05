# FUNCTIONAL-TRANSLATION-ATLAS · `CLAUDIA-GF-A02 · CS-04`

**Authoritative Source:** `D:\codex-runs\claudia-gf-a02-first-transplant-v01\cs03_cs04\cs03_cs04_results.json` (`cpu_s: 5,689.453`, `peak_rss_mib: 1,606.11`)  
**Firewall:** All permutations, primitive scales, ridge projections, MLP bridges (`7,094` params `<= 25k`), and local `E1` interface adaptations (`17,040` params `<= 50k`, `450` updates `<= 1,000`) fitted strictly on `TRAIN_fit` / `TRAIN_val`.

---

## 1. Translation Ladder Results (`T0` – `T6`) & Controls

| Configuration | Params (`TRAIN`) | `DEV_IN` (95% CI vs `S0`) | `DEV_DEPTH` | `DEV_SIZE` | Untouched `DEV_FRESH` | `ms/root` |
|---|---|---|---|---|---|---|
| `S0_native` (`E1`) | 0 (ref) | **0.9922** | **1.0000** | **1.0000** | 0.6328 (`fq 0.804`) | 7.61 |
| **`TPV2_R6_T0_identity`** | 0 | 0.9893 `[-0.68, +0.10]` | **1.0000** | **1.0000** | 0.6250 (`UNCERTAIN`) | 8.81 |
| **`TPV2_R6_T1_perm`** | 0 | **0.9893** `[-0.68, +0.10]` | **1.0000** | **1.0000** | **0.6328 (`0.00 pp`, `WITHIN`)** | 8.60 |
| `TPV2_R6_T2_perm_prim_scale` | 0 | 0.9873 `[-1.07, 0.00]` | **1.0000** | **1.0000** | 0.6211 (`UNCERTAIN`) | 9.04 |
| `TPV2_R6_T3_unconstrained` | 0 | 0.9893 `[-0.68, +0.10]` | **1.0000** | **1.0000** | — | 8.91 |
| **`TPV2_R6_T4_ridge_teacher`** | 1,514 | **0.9893** `[-0.68, +0.10]` | **1.0000** | **1.0000** | **0.6367 (`+0.39 pp`, `WITHIN`)** | 8.73 |
| `TPV2_R6_T4_task_linear` | 1,514 | 0.9834 `[-1.56, -0.29]` | **1.0000** | **1.0000** | — | 8.51 |
| **`TPV2_R6_T5_mlp_bridge`** | 7,094 | 0.9883 `[-0.88, 0.00]` | **1.0000** | **1.0000** | **0.6367 (`+0.39 pp`, `WITHIN`)** | 8.85 |
| `TPV2_R6_T6_local_interface` | 17,040 | 0.9834 `[-1.56, -0.29]` | **1.0000** | **1.0000** | **0.5078 (`-12.50 pp` BELOW)** | 8.54 |
| **`TPV3_R6_T0_identity`** | 0 | 0.9863 `[-1.17, -0.10]` | 0.9961 (`UNCERTAIN`) | 0.9922 | 0.6172 (`UNCERTAIN`) | 8.82 |
| `TPV3_R6_T1_perm` | 0 | 0.9863 `[-1.17, -0.10]` | **1.0000** | 0.9961 (`UNCERTAIN`) | 0.6211 (`UNCERTAIN`) | 8.30 |
| **`TPV3_R6_T2_perm_prim_scale`** | 0 | 0.9854 `[-1.27, -0.20]` | **1.0000** | **1.0000** | 0.6211 (`UNCERTAIN`) | 8.41 |
| `TPV3_R6_T3_unconstrained` | 0 | 0.9893 `[-0.68, +0.10]` | **1.0000** | **1.0000** | — | 59.63 *(outlier latency)* |
| **`TPV3_R6_T4_ridge_teacher`** | 1,514 | 0.9873 `[-0.98, 0.00]` | **1.0000** | **1.0000** | **0.6367 (`+0.39 pp`, `WITHIN`)** | 16.29 |
| `TPV3_R6_T4_task_linear` | 1,514 | 0.9863 `[-1.17, -0.10]` | **1.0000** | **1.0000** | — | 8.66 |
| **`TPV3_R6_T5_mlp_bridge`** | 7,094 | 0.9873 `[-0.98, 0.00]` | **1.0000** | **1.0000** | **0.6367 (`+0.39 pp`, `WITHIN`)** | 8.55 |
| `TPV3_R6_T6_local_interface` | 17,040 | 0.9844 `[-1.46, -0.20]` | **1.0000** | 0.9922 (`UNCERTAIN`) | **0.5898 (`-4.30 pp`)** | 8.56 |
| `CTRL_NativeE1_T5_mlp` | 7,094 | 0.9902 `[-0.49, 0.00]` | **1.0000** | **1.0000** | — | 7.85 |
| **`CTRL_RandomDonor_T5_mlp`** | 7,094 | 0.9873 `[-0.98, 0.00]` | **0.9688 (`BELOW`)** | 0.9961 (`UNCERTAIN`) | — | 7.50 |
| **`CTRL_PublicOnly_T5_mlp`** | 7,798 | **0.8867 (`-10.55 BELOW`)** | **0.9141 (`BELOW`)** | **0.8945 (`BELOW`)** | **0.5039 (`-12.89 BELOW`)** | 6.06 |
| `CTRL_RandomDonor_T6_local` | 17,040 | **0.9912** `[-0.49, +0.29]` | 0.9961 (`UNCERTAIN`) | 0.9883 (`UNCERTAIN`) | — | 7.84 |

---

## 2. Decisive Experimental Findings (`CT03`, `CT04`, `CT08`, `CT09`)

1. **Developed-donor computational translation beats both random-donor and public-only adapters (`CT04` Confirmed):**
   - `CTRL_PublicOnly_T5_mlp` (`7,798` params, no donor TP tensor state) stalls at **`0.8867 IN` / `0.9141 DEPTH` / `0.8945 SIZE` / `0.5039 DEV_FRESH`** (`-10.55 pp` to `-12.89 pp` regression).
   - `CTRL_RandomDonor_T5_mlp` (`7,094` params) fails `DEV_EXTRAP_DEPTH` (`0.9688`, `BELOW_MARGIN_REGRESSED`), whereas developed `TPv2`/`TPv3` with matched `T5_mlp` hit **`1.0000 DEPTH`** and **`0.6367 DEV_FRESH`**.
2. **Closed-form teacher-state ridge (`T4_ridge`, `0` task steps, `1,514` params) achieves peak Pareto efficiency:** For both `TPv2` and `TPv3`, `T4_ridge` hits `1.0000` on `DEPTH`/`SIZE` AND **`0.6367` (`+0.39 pp` above native `E1`) on untouched `DEV_FRESH`**, beating task-trained linear `T4_task` (`0.9834–0.9863`) and matching nonlinear `T5_mlp` (`0.6367`).
3. **Counterexample to naive local recipient adaptation (`T6_local` Overfitting, `CT09`):** Unfreezing `E1.node_in`/`edge_in` (`17,040` params) inflates `DEV_IN` even on a random donor (`CTRL_RandomDonor_T6 = 0.9912`), **yet collapses on unseen `DEV_FRESH`** (`TPV2_T6: 0.5078`, `B2` crashes `0.500 -> 0.095`; `TPV3_T6: 0.5898`). Translating into a *frozen* recipient preserves OOD compositional invariance far better than modifying the recipient's input projections on finite `TRAIN` data!
4. **Primitive-state calibration (`T2`) vs unconstrained seam scaling (`T3`):** For `TPv3`, `T2` (`8` primitive scales + exact source recomputation) cleanly restores `DEPTH=1.0000` & `SIZE=1.0000` with zero new task supervision, though unconstrained `T3` matched `DEV_IN` slightly higher (`0.9893` vs `0.9854`).
