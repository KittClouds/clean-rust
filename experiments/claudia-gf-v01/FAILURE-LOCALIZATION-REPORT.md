# FAILURE-LOCALIZATION-REPORT · CLAUDIA-GF

Structured localization of historical failures recovered in Stage 1 (`world-state-architectures-20261003-v01`) to guide Stage 2 architectural synthesis and multi-bank adapters.

---

## 1. Dissociation Map: Where Each Mechanism Breaks

| Phenomenon | Localized Site | Evidence | Architectural vs Bank Attribution |
|---|---|---|---|
| **Role-binding collapse** (`slots`, `film`, `experts`) | Pre-alignment mixing/splitting of random-orthonormal entity pointers | `AT` clauses ~`0.50`; `id-draw flip` `5–9%`; `slots8=slots16=slots32` (`~0.69`) | **Architectural defect:** destructive compression before bilinear / node-indexed addressing |
| **Grounding & multi-role interference** (`ruler`, `ruler-deep`, `ruler-30k`) | Soft cross-attention over entity-bearing tokens (`OPEN/CLOSE/TRANSFER:AT:1`, `UNKNOWN` recall `0.58`, policy table `0.950`) | `proof-ruler` fixes `4,003/4,225` (`94.7%`) errors using `ruler`'s own `fq` predictions | **Architectural defect:** attention fails crisp two-role variable routing and `UNKNOWN` absence boundaries |
| **Declared-completeness shortcut** (`graph`, `recurrent`, `recurrent-cond`) | Node/edge readout ignores `slot_location` / `slot_state` / `S_EDGE` when `observed_relations` edge is absent | `deletion-A` flip recovery `0.028–0.070` vs `tp` `0.888`; `886/888` `AT` deletions predicted `UNKNOWN` | **Joint Bank + Architecture gap:** `BANK-v3` always co-occurs `AT` + location slot in TRAIN; `graph` fails to gate on `slot` feature, whereas `tp` explicitly reads `M1`/`M2` slot channels |
| **Undeclared-slot swap & `CONNECTED` deletion-B drop** (`tp`) | `tp.read` + `cmlp` under-weights missing slot declarations vs missing facts on swapped/undeclared roles | `undeclared-slot` swap `0.028`, `deletion-B CONNECTED` `0.49` vs `graph` `deletion-B` `0.893` | **Joint Bank + Architecture gap:** `tp`'s bilinear inner product `u_x^T M2 u_y` conflates absent fact with absent slot when slot channels are sparse |
| **Container-variant OOD shift** (`graph`, `recurrent`) | `TAKE:positive:AT:1` on `stages 8-9` after training on `0-7` | Drops `1.0000 -> 0.9841` (`TAKE:AT:1` only); `tp` and `recurrent-cond` stay `1.0000` | **Architectural generalization defect:** global R-GCN node representation mixes container-conditional switching under larger graphs (`<=40` entities) |
| **Loop inertness** (`recurrent`, `recurrent-cond`) | Iteration depth `R = 1..8` | Flat `1.0000` at `R = 1` | **Bank scope limit:** `BANK-v3-expanded` clauses are strictly `<= 1` hop (no transitive reachability/planning DP required) |
| **GPU duplicate-index race** (`recurrent-cond`) | `archs2.py:186` `mk[bi[valid], ent[valid]] = self.mark(role[valid])` | `0.96` logit diff on CUDA when candidate has repeated entity across roles | **Implementation defect:** non-atomic overwrite instead of additive accumulation (`index_add_` / scatter-add) |
| **Rare `BLOCKED`/`CONNECTED` swap** (`graph`, `recurrent`, `recurrent-cond`) | 4 `legality-composed` DEV roots (`root_exact_all = 0.9994`) | Edge `BLOCKED=1, CONNECTED=0` swapped in `fq` predictions; `tp` gets `1.000` | **Minor residual:** dense edge-channel disentanglement slightly cleaner in `tp` bilinear unbinding |

---

## 2. Design Implications for CLAUDIA-GF Stage 2+

1. **Complementarity Hypothesis (`TP` + `Graph` Hybrid):** `tp` preserves exact bilinear declared-completeness (`deletion-A 0.888`) and size extrapolation (`1.0000`) at `0.56M` params, while `graph` captures neighborhood propagation and `deletion-B` (`0.893`) / undeclared-slot (`0.262`) behavior. A hybrid architecture must retain *explicit* bilinear/role-indexed slot-vs-fact contrast channels while supporting multi-hop relational message passing for `BANK-v4` and `BANK-v5`.
2. **Fix `recurrent-cond` Scatter Bug (`scatter_add`):** Any role-marking scatter into entity nodes must sum (`scatter_add_` / one-hot matmul) rather than index-assign when multiple roles can bind the same entity.
3. **Avoid Bank-v3 Saturation Trap:** `BANK-v3-expanded` cannot separate multi-hop world-state models because `R=1` suffices. `BANK-v4` (`planning`, `sokoban`, `sudoku`, `graph`, etc.) and `BANK-v5` (`bounded inquiry`, `0..3` missing slots, `cost`/`depth` Pareto DP) directly test multi-hop transition consequence and belief-state splitting.

---

## 3. Greenfield Stage 2–4 Localizations & Verified Fixes

| Phenomenon | Localized Site | Verified Root Cause | Experimental Repair & Result |
|---|---|---|---|
| **Width null lift (`tp_v0` vs `tp_v0_wide`)** | Flat role-binding channel without epistemic separation or transitive composition | `1.09M` params reproduces `0.43M` identically (`0.2998 root_all`, `0.0391 DEPTH`) | **Falsified capacity hypothesis**; solved via `tp_v1` -> `tp_v2` -> `tp_v3` (`1.0000` DEPTH/SIZE) |
| **`rgcn_v2` size extrapolation collapse (`0.5430`)** | `EpistemicRGCNLayer` edge-to-node & 2-hop composition gates | Sigmoid row-sums grew `5.42 -> 11.86` at `N=24..48`, washing out `REACHABLE` paths into `UNKNOWN` | **`rgcn_v3` (`EpistemicRGCNLayerV3`):** `max`-pool + sparse `ReLU`-clamped norm + softmax 2-hop (`DEV_EXTRAP_SIZE -> 1.0000`) |
| **`tp_v2` `d=6` & `R=7..8` decay (`0.961 -> 0.891`)** | `gate_edge_net` (1x logits) & `cap_total=3.07` cycle compression + blurry `sel` | `~0.08` gate leak on `VIOLATED` gates + transitive attenuation over cycles | **`tp_v3`:** `2x`-logit gates, `cap_step>=1.5`/`cap_total>=4.0`, crisp `sel/0.30` + canonical role pairs (`d=6 / R=6..8 -> 1.0000`) |
| **CUDA duplicate-index scatter race (`archs2.py:186`)** | Non-atomic `mk[bi, ent] = mark(role)` | Asynchronous overwrite when two candidate roles bind the same entity | **Fixed in `RecurrentCondv0`:** additive scatter yields `0.0000` `repeated_entity` max diff |
| **`E2` (`RGCN->TP`) & `E3` (`Parallel`) vs `E1` (`TP->RGCN`)** | Interface order & state aggregation | Funneling R-GCN outputs through a fixed TP matrix bottleneck (`E2`) or summing unaligned branches (`E3`) slightly underperforms TP role-binding feeding R-GCN propagation (`E1`) | **`E1_TPToRGCN`** reaches `0.9922` `DEV_IN root_all` + `1.0000` DEPTH/SIZE (`0.0` drift `R=6..8`) |
| **`BANK-v4` `Sokoban` (`0.53–0.60`) & `BANK-v5` `PZU` (`~17%` residual)** | Downstream multi-step spatial/belief rollout | Persists at `0.50–0.60` (`Sokoban`) and `0.8305` (`PZU ask_vs_act`) even under `DIAGNOSTIC_GOLD_SUBSTITUTION` | Pinpoints the next frontier: iterative planning/value rollout beyond `R=6` reactive encoding |
