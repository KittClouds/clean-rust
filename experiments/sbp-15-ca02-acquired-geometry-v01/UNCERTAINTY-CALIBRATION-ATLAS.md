# Uncertainty Calibration & Coverage Atlas (Stage C)

- **C3 Deterministic Lane Violations:** `0` (`pass=True`).
- **Pooled Calibrated Gaussian (`600` chains):** Issued `120/600` (`20.0%`), Simultaneous Unconditional Valid `120/600` (`20.00%`, Wilson95 `[16.99%, 23.39%]`), Conditional Violations given issued: `0`.
- **Calibration Claim Check (`issued >= 0.50` & `uncond_lower_Wilson95 >= 0.90`):** `False`.

| Cell | Issued% | Uncond Valid% [Wilson95] | Cond Viol | U0 Joint95 | U1 Joint95 |
|---|---:|---:|---:|---:|---:|
| `C_k1_s0.001` | `100.0%` | `100.0% [96.9%,100.0%]` | `0` | `8.3%` | `87.5%` |
| `C_k10_s0.001` | `0.0%` | `0.0% [0.0%,3.1%]` | `0` | `30.0%` | `86.7%` |
| `C_k30_s0.001` | `0.0%` | `0.0% [0.0%,3.1%]` | `0` | `32.5%` | `88.3%` |
| `C_k100_s0.001` | `0.0%` | `0.0% [0.0%,3.1%]` | `0` | `35.8%` | `90.8%` |
| `C_k30_s0.01` | `0.0%` | `0.0% [0.0%,3.1%]` | `0` | `39.2%` | `90.8%` |
| `C_stress_rank1_bias` | `0.0%` | `0.0% [0.0%,3.1%]` | `0` | `-` | `-` |
| `C_stress_shared_source` | `0.0%` | `0.0% [0.0%,3.1%]` | `0` | `-` | `-` |

## C5 · Shared vs Independent Ancestry (`500` trials, `kappa=30, sigma=0.001`)

- Shared ancestor pairwise error correlation `(d-1, d-1)`: `-0.3798` vs Independent redraw: `-0.0081`.
- Variance of 4-descendant mean: `0.882x` higher under shared ancestry.
