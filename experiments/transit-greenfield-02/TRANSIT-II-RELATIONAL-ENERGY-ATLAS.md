# TRANSIT · GREENFIELD II · Relational Energy & Two-Band Feasibility Atlas

Calibration of non-oracle DEV `kappa = lambda_par / lambda_perp` and exact linear feasibility intervals `[kappa_lo, kappa_hi]` on frozen `E3` mixed candidate pools.

| Model & Chain | E3 Feasible Rate | Median [kappa_lo, kappa_hi] | DEV k (M4) | DEV k (M5) |
| --- | --- | --- | --- | --- |
| gemma (root_concept->impl->spec) | 0.854 | [0.53, 6.13] | [3.0, 1.0, 1.0] | [2.0, 2.0, 2.0] |
| gemma (root_concept->impl->spec->early) | 0.896 | [0.46, 5.86] | [3.0, 1.0, 1.0] | [2.0, 2.0, 2.0] |
| jina (root_concept->impl->spec) | 0.875 | [0.66, 6.43] | [1.0, 1.0, 1.0] | [2.0, 2.0, 2.0] |
| jina (root_concept->impl->spec->early) | 0.750 | [0.63, 4.19] | [2.0, 1.0, 1.0] | [2.0, 2.0, 2.0] |

- Feasible `kappa` intervals exist for **`75.0%..89.6%`** of frozen disjoint `E3` queries with broad geometric widths (`~0.5..7.1`), allowing non-oracle DEV `kappa in [1.0, 3.0]` (M4) and `kappa = 2.0` (M5) to transfer reliably.
- Adding Orbital Woodbury nuisance metric `W` in **`M4_with_W_metric`** on clean `gf2_observatory` did NOT improve over plain M4 (`Gemma 2-hop: 0.479 vs 0.604`; `Jina 2-hop: 0.667 vs 0.729`), establishing that `W` only pays off under high template-distractor nuisance rather than generic multi-domain pools.
