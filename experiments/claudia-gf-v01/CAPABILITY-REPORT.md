# CAPABILITY-REPORT · `OWNER:GO | CLAUDIA-GF`

**Date:** `2026-12-01`  
**Scope:** Multi-axis capability evaluation of standalone `TP`, standalone `R-GCN`, `TP + R-GCN` hybrids (`E1–E4`), and baselines across the repaired curriculum (`gf_curriculum_v01`), `BANK-v4` (`7` domains), `BANK-v5` (`10` domains), `DIAGNOSTIC_GOLD_SUBSTITUTION` controls, and CPU/CUDA scaling.  
**Policy:** Non-scalarized reporting (zero composite score; dual `Qualification status` vs `Exploration status` tracked separately).

---

## 1. Repaired Teaching Environment (`gf_curriculum_v01`: `B1–B4`, Extrapolation, `R=1..8`)

Evaluated on cached `DEV_IN` (`1,024` roots: dense `B1` 8 cells, `B2` 5 role swaps including `repeated_entity` and `undeclared_slot`, `B3` depths `1..4`, `B4` paired minimal edits), `DEV_EXTRAP_DEPTH` (`256` roots, `d=5..6`), and `DEV_EXTRAP_SIZE` (`256` roots, `N=24..48`).

| Architecture | Params | `DEV_IN fq` | `DEV_IN clause` | `DEV_IN cand` | `DEV_IN root_all` | `EXTRAP_DEPTH root_all` | `EXTRAP_SIZE root_all` | `B2` / `B4 pair` (`DEV_IN`) | `R=6->8 DEPTH` |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| `OracleRef` | 0 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | `1.0000 / 1.0000` | Exact |
| `TypedMLP` | 457,105 | 0.7130 | 0.8940 | 0.6750 | 0.0693 | 0.2109 | 0.1445 | `fail / 0.0000` | — |
| `RulerBaseline` | 293,265 | 0.9719 | 0.9078 | 0.7121 | 0.1729 | 0.2695 | 0.3867 | `partial / 0.2109` | — |
| `tp_v0` | 434,039 | 0.8694 | 0.9592 | 0.8671 | 0.2998 | 0.0391 | 0.3633 | `0.41 un_sl fq / 0.67` | — |
| `tp_v0_wide` | 1,086,055 | 0.8696 | 0.9603 | 0.8706 | 0.2998 | 0.0391 | 0.3633 | Ties `tp_v0` | — |
| `tp_v1` | 754,295 | 0.9788 | 0.9939 | 0.9796 | 0.7988 | 0.3398 | 0.5312 | `1.0000 / partial` | — |
| `tp_v2` | 1,081,756 | **0.9994** | 0.9981 | 0.9940 | 0.9668 | 0.9648 | **1.0000** | `1.0000 / 1.0000` | `0.9919->0.9837` |
| `tp_v3` | 1,338,908 | 0.9987 | 0.9993 | 0.9979 | 0.9756 | **1.0000** | **1.0000** | `1.0000 / 1.0000` | **`1.0000` locked** |
| `rgcn_v0` | 3,785,489 | 0.9674 | 0.9909 | 0.9710 | 0.7812 | 0.7969 | 0.9023 | weak `B1_INCOMP_ABS` | — |
| `recurrent_graph_v0` | 1,752,593 | 0.9740 | 0.9932 | 0.9788 | 0.8193 | 0.9414 | 0.9570 | drifts `R=7..8` | `1.0000->0.9864` |
| `recurrent_cond_v0` | 1,755,281 | 0.9398 | 0.9951 | 0.9856 | 0.5605 | 0.9414 | 0.9570 | `1.0 rep_ent` | `0.9765->0.9259` |
| `rgcn_v1` | 1,324,532 | 0.9993 | 0.9992 | 0.9977 | 0.9814 | 0.8750 | 0.9336 | `1.0000 / 1.0000` | Fixed `L=3` |
| `rgcn_v2` | 952,582 | **0.9994** | **0.9999** | **0.9996** | **0.9932** | **1.0000** | 0.5430 | `1.0 / 0.125 SIZE_B4` | `1.0000` |
| `rgcn_v3` | 954,534 | 0.9990 | 0.9997 | 0.9991 | 0.9873 | **1.0000** | **1.0000** | `1.0000 / 1.0000` | **`1.0000` (`R=4..8`)** |
| **`e1_tp_to_rgcn`** | 1,079,347 | 0.9993 | 0.9998 | 0.9995 | **0.9922** | **1.0000** | **1.0000** | `1.0000 / 1.0000` | **`1.0000` (`R=4..8`)** |
| `e2_rgcn_to_tp` | 1,214,640 | 0.9989 | 0.9987 | 0.9958 | 0.9697 | 0.9883 | **1.0000** | slight `B1`/`DEPTH` loss | `0.9973->0.9964` |
| `e3_parallel_fusion` | 1,305,293 | **0.9996** | 0.9997 | 0.9991 | **0.9922** | 0.9844 | 0.9922 | `INCOMPLETE_ABSENT` | `0.9964->0.9864` |
| **`e4_coupled_recurrent`** | 1,179,133 | 0.9989 | **0.9999** | **0.9996** | 0.9873 | **1.0000** | **1.0000** | `1.0000 / 1.0000` | **`1.0000` (`R=6..8`)** |

**Key Curriculum Takeaways:**
1. **`e1_tp_to_rgcn` achieved the strongest overall curriculum profile**: `0.9922` `DEV_IN root_exact_all` (exceeding both `rgcn_v3` `0.9873` and `tp_v3` `0.9756`), `1.0000` `DEV_EXTRAP_DEPTH`, `1.0000` `DEV_EXTRAP_SIZE`, `1.0000` across `B2`, `B3`, and `B4`, and exact zero-drift stability from `R=4` through `R=8`.
2. **Both evolved standalone lineages achieved `1.0000` OOD depth & size extrapolation**: `tp_v3` (`1,338,908` params) and `rgcn_v3` (`954,534` params) both solve every `DEV_EXTRAP_DEPTH` and `DEV_EXTRAP_SIZE` root cleanly without late-step drift.
3. **Every model satisfied strict invariance**: `tp_v0..tp_v3`, `rgcn_v1..rgcn_v3`, and `e1..e4` all measured `0.0000` `id_redraw` flip rate and `0.0000` target-mutation leakage.

---

## 2. Multi-Domain `BANK-v4` & `BANK-v5` Integrated Capabilities

Evaluated on cached `DEV` (`3,584` V4 roots across 7 domains; `10,240` V5 roots across 10 domains) using strictly public inputs (`allow_diagnostic=False`) and compared against labeled `DIAGNOSTIC_GOLD_SUBSTITUTION` controls (`allow_diagnostic=True`).

### 2.1 `BANK-v4` (`D1/D2`, 7 Domains)

- **Grounding:** `e1_tp_to_rgcn` and `e4_coupled_recurrent` both reached **`1.0000` `root_exact_grounding`** (`100.00%` of all `3,584` DEV roots) vs `0.9989` for `rgcn_v3` and `0.8114–0.8119` for `tp_v2`, `ruler_baseline`, and `typed_mlp` (which drop to `0.8088` `cand_legality` on `api_binding`).
- **Decision (`ACT` vs `ASK`, Set-Valued Policy, Consequences):**
  - `e4_coupled_recurrent` leads `act_vs_ask_acc` (`0.9928`; `sokoban` `1.0000` vs `rgcn_v3` `0.6435`).
  - `e1_tp_to_rgcn` leads `act_argmax_in_opt` (`0.9719`, `1.0000` on `household` & `sudoku`).
  - `rgcn_v3` leads `mode_acc` (`0.9721`), `act_set_exact` (`0.9245`), and `next_state_acc` (`0.9592`).
- **Identified Domain Limit:** On `sokoban`, all 6 ordinary models and all 5 `DIAGNOSTIC_GOLD_SUBSTITUTION` models cap `act_argmax_in_opt` at `0.5000–0.5957`, isolating multi-step spatial push lookahead rather than grounding error.

### 2.2 `BANK-v5` (`D3`, 10 Domains, Bounded Inquiry & `partial_zero_unresolved`)

- **Integrated Hybrids Outperform Standalone `TP` and `R-GCN`:**
  - `e4_coupled_recurrent`: Highest `mode_acc` (`0.9359`), `act_argmax_in_opt` (`0.9451`), `act_set_exact` (`0.8164`), and `v5_ask_set_exact` (`0.8658`), with `0.9995` `root_exact_grounding`.
  - `e1_tp_to_rgcn`: **`1.0000` `root_exact_grounding`** across all `10,240` DEV roots, highest `next_state_acc` (`0.9490`), `mode_acc = 0.9353`, `act_set_exact = 0.7988`, `v5_ask_set_exact = 0.8573`.
  - `rgcn_v3`: Highest `act_vs_ask_acc` (`0.9549`) and `v5_ask_argmax_in_opt` (`0.9838`), `0.9867` `root_exact_grounding`, `0.7775` `act_set_exact`, `0.9182` `next_state_acc`.
  - `tp_v2` / `ruler_baseline` / `typed_mlp`: `0.8152–0.8438` `mode_acc`, `0.6497–0.6675` `act_set_exact`, and `0.5385–0.5566` `v5_ask_set_exact`.
- **`partial_zero_unresolved` (`512` DEV Partial Roots with Zero `UNRESOLVED` Grounding Entries, `222` Requiring `ASK`):**
  - `rgcn_v3`, `e1_tp_to_rgcn`, and `e4_coupled_recurrent` all achieve `0.8305` `act_vs_ask_acc` and `1.0000` optimal `ACT`/`ASK` choice (`act_argmax_in_opt=1.0`, `v5_ask_argmax_in_opt=1.0`), +13.6pp over `tp_v2` (`0.6949`) and +27.1–28.4pp over `ruler_baseline` (`0.5593`) and `typed_mlp` (`0.5466`).
- **Diagnostic Control (`DIAGNOSTIC_GOLD_SUBSTITUTION`):** Substituting gold grounding/consequence into public fields under explicit `allow_diagnostic=True` testing yields `rgcn_v3` `root_exact_grounding -> 1.0000 (V4)`, `0.9914 (V5)`, yet neither `BANK-v4` Sokoban (`0.5000–0.5957`) nor `BANK-v5` `partial_zero_unresolved` `act_vs_ask` (`0.8305`) jumps to `1.0`, confirming downstream inference depth and branching rollout—not input grounding noise—limit those two slices.

---

## 3. Architectural Scaling, Memory & Encode-Once Pareto Frontier

Measured across `K=1..83` candidates, `N=8..64` entities, and `R=1..8` rounds (`scaling_benchmark.json`, `all_passed=True`):

- **Runtime State Scaling:** `tp_v2`/`tp_v3` maintain constant state size (`928.1 KiB` at both `N=8` and `N=48`) and flat CUDA VRAM (`16.9–18.1 MB` at `N=64`), whereas `rgcn_v3`/`e1_tp_to_rgcn` grow quadratically in graph edges (`60.3 -> 1,593.2 KiB` from `N=8 -> 48`; `31.7–33.7 MB` VRAM at `N=64`).
- **Encode-Once Candidate Reuse:** At `K=83` candidates, encode-once reuse delivers **`16.18x` CUDA / `12.23x` CPU sequential speedup** (`73.26x` batched+reuse CPU speedup) on `e1_tp_to_rgcn` and **`9.90x` CUDA / `10.91x` CPU** on `rgcn_v3`, whereas candidate-conditioned `recurrent_cond_v0` suffers **`1.00x` reuse speedup** (`15.17x` linear CPU latency explosion `23.58 -> 357.81 ms`).
- **Non-Dominated Pareto Frontier (`PARETO-CANDIDATES.json`):**
  1. `e1_tp_to_rgcn`: Curriculum accuracy & encode-once speed champion (`0.9922` `DEV_IN`, `1.0000` DEPTH/SIZE, `1.0000` V4/V5 grounding, `16.18x` CUDA reuse).
  2. `e4_coupled_recurrent`: Maximum `BANK-v5` joint decision & set policy accuracy (`0.9451` `act_in_opt`, `0.8164` `act_set_exact`, `0.8658` `v5_ask_set_exact`), higher compute (`85.0ms` CPU / `207.9ms` CUDA `@K83`).
  3. `rgcn_v3`: Compact standalone parameter efficiency (`954K` curriculum / `722K` BANK params, strong `BANK-v4` `mode_acc = 0.9721` and `next_state = 0.9592`).
  4. `tp_v3`: Constant-memory standalone algebraic reasoner (`928.1 KiB` constant across `N=8..64`, `1.0000` `DEV_EXTRAP_DEPTH` & `DEV_EXTRAP_SIZE`, zero `R=6..8` drift).
