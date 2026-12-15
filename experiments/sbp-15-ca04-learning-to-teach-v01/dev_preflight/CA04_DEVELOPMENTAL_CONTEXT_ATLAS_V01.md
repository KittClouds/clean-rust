# CA-4 Phase P4 · Developmentally Contextual Teaching Atlas (`S = (e, d)`)

## 1. Deterministic Query-Equivalence / Update-Divergence Witness

- Pre-update public query difference (`5` probes): `0.00e+00`
- Post-update (`f(e0)=1.5`) public query divergence: `1.439096` (`||w_d0 - w_d1||_2 = 1.258741`)

## 2. Longitudinal Context Lanes `D0..D6` Across Environments (`24` Tasks / Episode)

| Environment | `D0` None | `D1` Static | `D2` HistCtx | `D3` Reval | `D4` Stale | `D5` ShamHist | `D6` Oracle | `D3` Overhead Cost |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `hist_cond` | 2.8753 | 1.7185 | 1.3381 | 1.5579 | 1.6224 | 2.6391 | 1.3475 | 32.04 |
| `abrupt_shift` | 2.7468 | 2.1613 | 2.1667 | 1.4277 | 2.0126 | 2.6725 | 1.3463 | 23.32 |
| `gradual_drift` | 1.5491 | 1.5740 | 1.5119 | 1.3959 | 1.2536 | 1.9091 | 1.0722 | 36.44 |
| `neg_econ_rapid` | 0.0846 | 0.0892 | 0.0847 | 0.0884 | 0.0872 | 0.0884 | 0.0781 | 57.72 |

## 3. Abrupt Shift Drift-Detection & Refresh Metrics (`t_shift = 12`)

- Detection within <= 2 tasks: `17/18` (`94.4%`), False invalidations pre-shift: `0`
- Mean validity horizon: `12.17` tasks | Mean revalidations/ep: `21.61` | Mean reacquisitions/ep: `0.94`
- `D3` MSE before shift (`t<12`): `1.2850` -> post-shift (`t>=12`): `1.5705` (vs `D1` static post-shift `3.0377`)

- **Negative-Economics Regime (`neg_econ_rapid`):** `D3` overhead `57.72` units vs MSE reduction `-0.0038` -> non-break-even confirmed.
