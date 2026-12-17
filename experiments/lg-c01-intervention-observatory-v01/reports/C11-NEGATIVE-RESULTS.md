# C11 · Negative Results, Failures & Architectural Boundaries

1. **Root Cause of `exp_ch23_workshop_blade.py` Rank-1 Collapse (`C11-00` & `C11-01`):**
   - Although Weyl split-half (`0.00355`) cleanly admitted `cand_ranks = [1, 2, 3, 4, 5, 6]`, open-loop finite-sample SVD (`fit_forward_oom`) on the cyclic `6`-ring drifted slightly negative during `4,000` validation steps (`rank_3 step 22 [-0.663, 1.668]`, `rank_4 step 6`, `rank_5 step 5`, `rank_6 step 100 [-0.077, 1.078]`), disqualifying `ranks 3–6` under pre-update cone auditing (`SPECTRAL_CONE_VIOLATION`) and leaving `rank_2` (`NLL=0.69314`) `< nll_margin=0.003` over `rank_1`, resulting in **`COLLAPSED_TO_RANK1_AFTER_CONE_REJECTION`** on raw cyclic rings (`N=16,000`). On non-cyclic `2`-state hidden switches, autonomous rank discovery cleanly recovered **`rank=2`** (`NLL=0.631665 < Markov1 0.640653`).
2. **Causal Action Support Wall (`C11-03`):**
   - When $A_t \equiv 1$ (`6_missing_action_support`), predictive error remains `0.3209`, yet causal recovery of `(2, 5, A)` is **`0/24`** (`PREDICTIVE_ONLY_NO_ACTION_SUPPORT`). Hidden (`2_controlled_blind`) and 1-step-late (`3_controlled_late_a`) actions yield `0/24` (`0.693147`). Triple-lag parity `(A, 2, 3, 5)` defeats pairwise bias `0/24`.
3. **Imperfect Un-enumerated Coverage at Scale (`C11-04`):**
   - At `H=16`, zero-enumeration `PARALLAX-2` covers `89.11%` (`499/560`, confirm) leaving `61` triples uncovered (matching its `14/16` discovery vs `0/16` fixed `H=8`); at `H=32`, coverage drops to `31.05%` (`1540/4960`). On `beyond_29`, `PARALLAX-2` cleanly emits **`NO_STRUCTURE_FOUND_WITHIN_SCOPE` (`0/16` FPs)** without asserting proven fairness.
4. **Pairwise-Invisible Interactions (`C11-06`):**
   - On `6_higher_order_triple_012` (`X[0] ^ X[1] ^ X[2]`), pairwise residual `FactoredPSRfManager` misses the `3`-way interaction (`[[0]..[5]]`), exposing an honest higher-order blindness boundary.
5. **Online Memory Cost Tradeoff in Blind Crucible (`C11-07`):**
   - `ABL_NO_JOINT_MEMORY` achieved `net_dev_utility = +0.2190` vs `ADAPTIVE_WORKSHOP_V3 = +0.2161` when stream history `y[:8000]` was directly available in-session (because passive `64 KiB` bundle ingestion pays `mem_penalty` without online recall need), demonstrating that joint-bundle retention earns its rent specifically on **offline archive-only retrospective discovery (`C11-05`: `256/256` vs `1/256`)**.
