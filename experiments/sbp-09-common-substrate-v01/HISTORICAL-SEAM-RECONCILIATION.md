# HISTORICAL-SEAM-RECONCILIATION · FIREFLY XI (`SBP-09 Stage 0`)

## 1. Stage 0A — Closure of FIREFLY X (`SBP-08`) Seams

- SBP-08 source integrity verified (`True`), preserving failed `X-C6` gate (`+0.0236 < +0.05`).
- **Full Unified Trajectories (`T in {1, 10, 100, 500}`):** `unified_full_atomic` ties `typed_cooperative` to `0.0e+00` across ALL horizons (`T=1: +0.1500`, `T=10: -0.0214`, `T=100: +0.0912`, `T=500: +0.0892`), with identical `0.00` peak protected damage.
- **Schema-Aware Unified Interpreter Control (`D5`):** Matches `typed_frozen_composition` identically (`0.0e+00` diff) on both `B_heldout_known_combos` (`+0.2500`) and `C_unseen_primitive_OOD` (`+0.0000` safe abstention) using the exact same primitive library and contract guard.

## 2. Stage 0B — FF-Mosaic Memory Seam Audit

- Near-collision cosine (`0.877` >= `0.72`): similarity merging collides slot `1 -> 0` even under equal public keys (`err=True`), whereas `direct_sparse_indexed` recovers exact slot `1` at complete codebook-billed cost (`4736 B` vs `4730 B`, tracemalloc measured `1584 B`).

## 3. Stage 0C — Spectral Cut-Rank & Initial Resource Correction

- Corrected binary `Delta_ABC(2)` flattenings: ranks `{'A|BC': 2, 'B|AC': 2, 'C|AB': 2}`, `log2(rank) = 1.0` (replacing SBP-08's erroneous `1.5` half-sum note).
- Verified direct-sum geometric mean counterexample `(2,1) (+) (1,2) = (3,3)`: `sqrt(2)+sqrt(2) = 2.8284 != 3.0` (`additivity_broken=True`).
- Verified initial cached tensor accounting: `H_target=3.0 <= H_initial=2.0 + H_wire=2.0` (`True`).

## 4. Stage 0D — Instrument Qualification

- Blocked forbidden latent fields: `12/12` (`True`), arm-order invariance `True`, independent per-arm RNG `True`.
- **Stage 0 Disposition:** `PASS`.
