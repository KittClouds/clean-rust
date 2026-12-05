# CA-4 Phase P4 · Developmentally Contextual Teaching Atlas (`S = (e, d)`)

## 1. Deterministic Query-Equivalence / Update-Divergence Witness

- Pre-update public query difference (`5` probes): `0.00e+00`
- Post-update (`f(e0)=1.5`) public query divergence: `0.933831` (`||w_d0 - w_d1||_2 = 1.063734`)

## 2. Longitudinal Context Lanes `D0..D6` Across Environments (`24` Tasks / Episode)

| Environment | `D0` None | `D1` Static | `D2` HistCtx | `D3` Reval | `D4` Stale | `D5` ShamHist | `D6` Oracle | `D3` Overhead Cost |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `hist_cond` | 2.7196 | 2.1084 | 1.3734 | 1.7878 | 2.1000 | 2.5576 | 1.3568 | 44.61 |
| `abrupt_shift` | 2.6575 | 1.9586 | 1.9657 | 1.4004 | 2.0255 | 2.5127 | 1.2579 | 22.69 |
| `gradual_drift` | 1.6650 | 1.4558 | 1.4625 | 1.1110 | 1.1688 | 1.7558 | 0.9632 | 50.08 |
| `neg_econ_rapid` | 0.0916 | 0.0948 | 0.0930 | 0.0912 | 0.0893 | 0.0910 | 0.0768 | 50.42 |

## 3. Abrupt Shift Drift-Detection & Refresh Metrics (`t_shift = 12`)

- Detection within <= 2 tasks: `81/90` (`90.0%`), False invalidations pre-shift: `0`
- Mean validity horizon: `12.09` tasks | Mean revalidations/ep: `20.96` | Mean reacquisitions/ep: `0.90`
- `D3` MSE before shift (`t<12`): `1.2623` -> post-shift (`t>=12`): `1.5385` (vs `D1` static post-shift `2.6549`)

- **Negative-Economics Regime (`neg_econ_rapid`):** `D3` overhead `50.42` units vs MSE reduction `+0.0004` -> non-break-even confirmed.
