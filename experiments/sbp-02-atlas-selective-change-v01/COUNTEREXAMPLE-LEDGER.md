# COUNTEREXAMPLE LEDGER · `SBP-02` (`Section 11`)

All 10 required minimal counterexamples verified in [exp01_counterexamples_hc.json](file:///C:/code%20land/clean-rust/experiments/sbp-02-atlas-selective-change-v01/data/exp01_counterexamples_hc.json):

| ID | Description | Minimal Fixture | Measured Quantities | Attribution Category |
|---|---|---|---|---|
| `CE-01` | Identical addresses requiring different updates | `d=4`, $k_0 = k_1 = [1,0,0,0]$ | `r_norm=0.0`, `feasible=False`, min leak `1.0` | **Mathematical impossibility** (linear span) |
| `CE-02` | Target inside protected span, low pairwise cosine | `d=16`, 8 orthonormal protected, $k_0=\text{mean}$ | `max_pair_cos=0.3536`, `r_norm=4.26e-16`, `feasible=False` | **Mathematical impossibility** (linear span) |
| `CE-03` | Moderate pairwise cos, severe collective ill-conditioning | `d=16`, + `0.015` residual | `max_pair_cos=0.3535`, `r_norm=0.015`, `u_norm=66.67`, `cond=133.34` | **Mechanism geometry** (collective residual collapse) |
| `CE-04` | Exact vs regularized under collinear noise | `d=8`, $\rho=0.96, \sigma=0.10$ | `G04_noisy` (`E=0.1093, L=0.0974`) vs `G05` $\lambda=0.25$ (`E=0.4914, L=0.3785`) | **Mechanism design / calibration** (Tikhonov collinear leak vs exact inversion) |
| `CE-05` | Over-regularized false stability | `d=8`, $\rho=0.96, \lambda=3.0$ | `E_target_failure=0.7958`, `L_protected=0.1910`, `u_norm=0.2049` | **Poor calibration** (suppression masquerading as stability) |
| `CE-06` | Repeated small writes causing drift | `d=8, K=4, \sigma=0.05`, 100 writes | `protected_key0_drift=0.1489` (`0.8758` in `World D` $d=16$) | **Mechanism design** (estimation-error random walk) |
| `CE-07` | Overcomplete address match=1.0, content fails | `d=16, K=48` | `address_acc=1.0000`, `dense_readout_cosine=0.5446` | **Insufficient capacity** (rank $16 < 48$) |
| `CE-08` | Sparse LRU active-slot fidelity masking eviction loss | `max_slots=6`, 20 keys | `active_slot_acc=1.0`, `population_retention=0.3000`, `lost=0.7000` | **Insufficient capacity** (hard slot limit) |
| `CE-09` | Observationally equivalent twin worlds | Midpoint query $(e_0+e_1)/\|\cdot\|$ | `cos_e0=cos_e1=0.9899`, `forced_error=0.50` | **Missing information** (non-identifiability) |
| `CE-10` | Spurious superiority from stale-index comparator bug | `SBP-01` fixed6 `pop()` bug | `bugged=0.0798` vs `repaired=0.4286` (`dense=0.7536`) | **Instrument error** (list index shift on `pop`) |
