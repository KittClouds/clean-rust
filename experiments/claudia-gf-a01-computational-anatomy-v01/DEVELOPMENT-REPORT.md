# DEVELOPMENT-REPORT · `CLAUDIA-GF-A01`

**Campaign:** `claudia-gf-a01-computational-anatomy-v01` | **Mode:** Exploratory Mechanistic Dissection & Native Extraction

---

## 1. Developmental Genealogy & Mechanistic Turning Points

1. **Width Without Mechanism Fails (`tp_v0` -> `tp_v0_wide`):** Increasing TP width/parameters `2.5x` (`434K -> 1.086M`) yielded `0.0000` gain on `DEV_IN` (`0.2998`), `DEPTH` (`0.0391`), and `SIZE` (`0.3633`).
2. **Role Addressing Precedes Conjunction & Depth:** `ruler_baseline` achieves `0.9961` `B2_in_domain` and `0.9922` `repeated_entity`, yet stalls at `0.1729` `DEV_IN` root exactness (`perm_acc=0.8004`, `B4 pair_ex=0.2109`). `tp_v1` solves `B2` (`1.0000`) and unary `COMPLETE_ABSENT` (`1.0000`), but fails `d>=2` multi-hop (`0.5312..0.5547`).
3. **Degree/Size Dilution Fix (`rgcn_v2` -> `rgcn_v3`):** `rgcn_v2` reaches `0.9932` `DEV_IN` and `1.0000` `DEPTH`, then drops to `0.5430` on `DEV_EXTRAP_SIZE` (`n_ent=24..48`). Sparse ReLU-clamped normalization + bounded softmax composition in `rgcn_v3` restores `1.0000` `SIZE`.
4. **Sharp Algebraic Stabilization (`tp_v2` -> `tp_v3`):** `2x` logit gates + raised Frobenius caps (`1.5+sp`, `4.0+sp`) eliminate `R=6->8` depth-6 regression (`tp_v2: 0.9609 -> 0.8906` vs `tp_v3: 1.0000 -> 1.0000`) and contract cleanly (`DEV_IN RelΔ = 0.0062` at `R=12`, entity-insertion drift `1e-5`).

## 2. Developmental Opportunities Surfaced by A01

1. **`TPv3`-Core Injection into `E1` and `BANK` Backbones (`High Opportunity`):** Currently `E1_TPToRGCN._TPCore` wraps **`TPv2`**, not `TPv3` (`1x`-logit gates, `1.0+sp` caps), and `BankUnifiedModel` omits `M1_up` and `TPv3` readouts completely.
2. **Sokoban Multi-Step Rollout & Inquiry Mode Calibration (`High Opportunity`):** Neither `_DIAG` unmasked partial supervision nor naive same-checkpoint `gold_*_proj` substitution closes `BANK-v4 Sokoban` (`0.5851..0.5957` `act_in_opt`, `Rank<=3 = 0.9787`) or `BANK-v5 PZU` `ACT` over-prediction (`0.7582` precision despite `1.0000` legality). Dedicated inquiry-value and transition-consistency objectives remain unexplored.
3. **Separable Extraction Pattern vs Coupled Recurrence (`Architectural Guidance`):** Feed-forward hierarchical composition (`E1`: `ORG-01 -> ORG-02 -> ORG-03`) supports bit-exact `0.0`-diff surgical extraction (`0.5%` TP organ controls `63.4 pp` of root accuracy), whereas tight per-step bidirectional coupling (`E4`) entangles causal pathways (`q_tp = 0.0` causal flip despite `0.9783` MLP accessibility; `R=2` patches wash out `1.0000 -> 0.6884` by `R=6`).

## 3. Resource & Operational Summary

Across `17` logged CPU-only (`CUDA_VISIBLE_DEVICES="-1"`) executions at verified `BELOW_NORMAL_PRIORITY_CLASS`:
- Cumulative Wall Time: `2,137.42 s` | Cumulative CPU Time: `3,711.72 s` (`61.86 min <= 120 min` budget)
- Peak RSS: `1,780.676 MiB` (`max incremental = 1,285.567 MiB <= 2,048 MiB` target)
- Min Host Free RAM Observed: `4,105.71 MiB` (`>= 2,048 MiB` floor) | Zero `__pycache__` artifacts.
