# CONSTELLATION · FEASIBLE-WEIGHT POLYTOPE & ROBUSTNESS ATLAS (`C07`, `C09`)

Exact active-set primal-dual simplex (`exact_lp.py` & Rust `FactorFeasibilityOracle`) verified primal-dual gap `< 1e-15` across synthetic and empirical populations.

## Natural Population: `H0-SCALE` (`24` answerable queries × `4` factors)
- **Single-factor feasibility:** `gemma_sem = 8/24`, `jina_sem = 10/24`, `lexical_bm25 = 10/24`, `ast_anchor_struct = 0/24`
- **Multi-factor additive feasibility:** **`18/24`** (`75.0%`, `irreducible cooperative = 1`)
- **Robust feasibility under uniform score perturbation `+-eps`:** `eps=0.01 -> 18/24`, `eps=0.02 -> 18/24`, `eps=0.05 -> 15/24`
- **Mean optimal margin `gamma*`:** `0.1422` | **Mean feasible simplex volume:** `0.5942`
- **Multi-obligation simultaneous all-gold feasibility:** `3/22`
- **Leave-one-out removal mean margin drop `delta_i`:** `lexical_bm25 = 0.0528`, `ast_anchor_struct = 0.0201`, `gemma_sem = 0.0136`, `jina_sem = 0.0111`
- **3-fold grouped CV Hit@1 transfer:** Best single `0.4583` (`jina_sem`) -> **`0.6250`** (`equal_weights` & `dev_calibrated_weights`).

## Structured Observatory: `GF2 Observatory` (`48` entity-disjoint `root -> spec` queries × `4` factors)
- **Single-factor feasibility:** **`0/48` on every single factor** (`Hit@1` `0.0000`–`0.0208`)
- **Multi-factor additive feasibility:** **`48/48` (`100%` irreducible cooperative)**
- **Held-out Hit@1 transfer:** `equal_weights = 0.0625` vs **DEV-calibrated weights = `1.0000`**!
