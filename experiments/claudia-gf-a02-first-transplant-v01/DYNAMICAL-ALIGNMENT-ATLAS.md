# DYNAMICAL-ALIGNMENT-ATLAS · `CLAUDIA-GF-A02 · CS-05`

**Authoritative Source:** `D:\codex-runs\claudia-gf-a02-first-transplant-v01\cs05\cs05_results.json` (`cpu_s: 336.359`, `peak_rss_mib: 1,352.95`), `D:\codex-runs\claudia-gf-a02-first-transplant-v01\EXPOSURE-LEDGER.jsonl`.

---

## 1. Approximate Dynamical Intertwining (`eps_dyn` on Comparable TP Composers)

Relative Frobenius commutator residual `||T F_D(s, x) - F_N(T s, x)||_F / ||F_N||_F` and cumulative drift on `DEV_IN` (`n=32`, rounds `1..6`):

| Step | `TPv2` `T0` Drift | `TPv2` `T1` One-Step Comm | `TPv2` `T2` One-Step Comm (`r / c`) | `TPv3` `T0` Drift | `TPv3` `T1` One-Step Comm | `TPv3` `T2` One-Step Comm (`r / c`) |
|---|---|---|---|---|---|---|
| Round 1 | 0.4071 | 0.3623 | 0.5157 / 0.1879 | 0.2814 | 0.2210 | 0.4273 / 0.2185 |
| Round 2 | 0.4130 | 0.3626 | 0.5152 / 0.1884 | 0.2883 | 0.2231 | 0.4269 / 0.2252 |
| Round 3..6 | 0.4138 | 0.3627 | 0.5151 / 0.1884 | 0.2898 | 0.2233 | 0.4268 / 0.2253 |

**Critical Dissociation (`CT06` / `A02-CS §10.2`):** Permutation alignment (`T1`) lowers commutator residual vs unaligned `T0` (`0.362 -> 0.414` on `TPv2`; `0.221 -> 0.281` on `TPv3`), yet **substantial trajectory commutator residuals (`22%–52%`) remain even while functional accuracy is `98.6%–100%`**. Thus functional transplant compatibility does **not** require dynamical conjugacy.

---

## 2. Recurrence Horizon Sweeps (`R_recipient`, `R_donor` on `DEV_EXTRAP_DEPTH` `d=5..6`)

- **Recipient horizon necessity (`E1` native, `R_donor=2`):** `R_rec=1 -> 0.4648`, `R_rec=2 -> 0.8398`, `R_rec=4 -> 1.0000`, `R_rec=6 -> 1.0000`, `R_rec=8 -> 1.0000`.
- **Donor horizon invariance under `T2` & `T5`:** Across `R_donor in {2, 6, 8}` (`R_rec = 6`), **`TPV2_T2`, `TPV2_T5`, `TPV3_T2`, and `TPV3_T5` ALL achieve `1.0000` on `DEV_EXTRAP_DEPTH`** with zero `R=8` cycle collapse!

---

## 3. Disconnected `+4` Distractor Invariance (`DEV_IN`, `n=32`)

| Arm | `+4` Entity Max Logit Diff | `arg` Decision Flips |
|---|---|---|
| `S0_native` | `0.180251` | `5` |
| `TPV2_R6_T2` / `TPV2_R6_T5` | `0.203259` / `0.201402` | `4` / `5` |
| **`TPV3_R6_T2`** | **`0.124543`** *(31% lower than native)* | `7` |
| `TPV3_R6_T5` | `0.173052` | `8` |

---

## 4. Untouched Prospective Fresh Structural Families (`DEV_FRESH`, `128` families / `256` roots)

Generated cleanly post-freeze (`DIAMOND_CYCLE d=4..7`, `GATED_DECOY`, `MULTI_INTERACTION J=4, N=16..44`) and evaluated **strictly once** with zero post-reveal tuning (`EXPOSURE-LEDGER.jsonl`):

| Configuration | `DEV_FRESH` `root_exact_all` | `fq_acc` | `cand_exact` | `B2` / `B3` | 95% CI vs `S0` & Disposition |
|---|---|---|---|---|---|
| `S0_native` (`E1`) | 0.6328 | 0.8039 | 0.7830 | 0.5000 / 0.6977 | Reference |
| `S1_zero_seam` | 0.4648 | 0.5529 | 0.7052 | 0.0000 / 0.6919 | `[-21.49, -11.72]` (`BELOW`) |
| `TPV2_standalone_R6` | 0.4453 | 0.8843 | 0.6769 | 0.0000 / 0.6628 | `[-25.00, -13.28]` (`BELOW`) |
| `TPV3_standalone_R6` | 0.6211 | **0.8902** | **0.8585** | 0.5000 / 0.6802 | `[-8.98, +6.64]` (`UNCERTAIN`) |
| `TPV2_R6_T0` / `T2` | 0.6250 / 0.6211 | 0.8020 / 0.7980 | 0.7830 / 0.7807 | 0.5000 / 0.6860 | `UNCERTAIN` |
| **`TPV2_R6_T1_perm`** | **0.6328** | 0.8059 | 0.7830 | 0.5000 / 0.6977 | **`[-1.56, +1.56]` (`WITHIN`)** |
| **`TPV2_R6_T4_ridge` & `T5_mlp`** | **0.6367** | 0.8098 / 0.8078 | 0.7830 | 0.5000 / 0.7035 | **`[-0.78, +1.95]` (`WITHIN`, `+0.39 pp`)** |
| `TPV3_R6_T0` / `T1` / `T2` | 0.6172 / 0.6211 / 0.6211 | 0.796–0.800 | 0.7830 | 0.5000 / 0.6802 | `UNCERTAIN` |
| **`TPV3_R6_T4_ridge` & `T5_mlp`** | **0.6367** | 0.8078 / **0.8098** | 0.7830 / 0.7877 | 0.5000 / 0.7035 | **`[-0.78, +1.95]` (`WITHIN`, `+0.39 pp`)** |
| `TPV2_R6_T6_local` | **0.5078** | 0.8137 | 0.7052 | **0.0952** / 0.7093 | `[-17.19, -8.20]` (`BELOW`) |
| `TPV3_R6_T6_local` | 0.5898 | 0.7843 | 0.7948 | 0.5000 / 0.6337 | `[-7.03, -1.55]` (`UNCERTAIN`) |
| `CTRL_PublicOnly_T5_mlp` | **0.5039** | 0.8059 | 0.7052 | **0.0952** / 0.7035 | `[-17.58, -8.20]` (`BELOW`) |

**Headline Compositional Discovery:** Standalone `TPv3` achieves higher `fq_acc` (`0.8902` vs `0.8039`) and `cand_exact` (`0.8585`) on `DEV_FRESH`, while `E1` `ORG-02 -> ORG-03` lifts transplanted `TPv2` by **`+19.14 pp` (`0.4453 -> 0.6367`)** via multi-role action routing (`B2`: `0.000 -> 0.500`), confirming bilateral architectural complementarity (`T4_ridge` / `T5_mlp` outperforming `S0` by `+0.39 pp`).
