# `SYMBIOGENESIS-P2` — Pre-Committed Predictions (Phase II: Fano / Random Configs & Coupled `CAP × SYNAPTOGENESIS`)

- **Frozen live donors (100% untouched):**
  - `cap-frozen` (`080-cap-frozen`, `research:run:ginger-kitsune-odin-lab-v01:cap-frozen:f570339709f1f41c1b3c`)
  - `synaptogenesis-frozen` (`081-synaptogenesis-frozen`, `research:run:ginger-kitsune-odin-lab-v01:synaptogenesis-frozen:ade9608b73312d9b8fb6`)
  - `credit/src.crd_clamp`
- **No modifications** to any frozen directory (`080`, `081`, `082`, `083`).

## Pre-Committed Predictions

1. **P2-1 (Fano `PG(2,2)` Pairwise Optimality):** Across `7`-line `3`-input-per-cell hypergraphs, `FANO_HYPER` achieves exact **`21 / 21` (`100.00%`)** pairwise coverage (`λ = 1`) and **`100.00%`** solvability on `PAIR_XOR`, strictly beating the mean of `12` degree-matched random `7×3` hypergraphs (`RANDOM_HYP3`) and perturbed Fano mutants (`FANO_MUT1/2/3`).
2. **P2-2 (Plastic Rewiring Closes Random Gap):** Starting from random `7×3` hypergraphs with missing pairs, `PLASTIC_G_RAND` (error-gated online line rewiring on training episodes only, zero oracle) raises pairwise solvability sharply above static `RANDOM_HYP3` while using modest extra rewiring steps.
3. **P2-3 (Coupled `CAP × SYNAPTOGENESIS` Non-Interference & Dual Competence):** Running `cap-frozen` and `synaptogenesis-frozen` LIVE together in `COUPLED_CAP_SYNAPTO`:
   - Preserves `synaptogenesis-frozen` noise immunity (`B1_10% >> PLAIN_UNREG`) and unannounced return accuracy (`Ret1_A`, `Ret2_A`) across `A → B10% → A → B10% → A`.
   - Preserves `cap-frozen` exact conservation (**`0` drift** across all checks), low unseen MAE across `Law 1 → Law 2 → Law 1`, and active reversals + sheltered wakes.
   - Reports exact **combined resident bytes** honestly alongside both single-organ ablations.
4. **P2-4 (Honest Cost Check):** `COUPLED_CAP_SYNAPTO` will carry strictly higher static memory than either organ alone (`sizeof(Cap_Model) + sizeof(Ctx_Bank)`); synergy must be evaluated on **joint** capability (noise immunity + return + unseen relational generalization) rather than pretending free memory.
