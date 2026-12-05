# COLLECTIVE-STABILITY-ATLAS · FIREFLY XII (`SBP-10 Stage B`)

## 1. Exact Switched Linear Reference (`B1`)

- `rho(A) = 0.5`, `rho(B) = 0.5`, `rho(BA) = 1.45710678` (`exact = 1.45710678`).
- Rollout `x0=(1,1)` (`T=16`): `fixed_A final = 0.0005`, `fixed_B final = 0.0005`, **`alternating_AB final = 26.54981`** (peak `26.54981`).

## 2. Coupled Feedback Topologies (`B3`)

| Topology | Spectral Radius | Terminal Dev | Peak Dev | Cum Exposure | Worst-Role Peak | Settling Tick |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `independent_roles` | 0.5500 | 0.1413 | 0.8964 | 14.7089 | 0.8933 | 35 |
| `weak_stable_coupling` | 0.6294 | 0.1651 | 0.8886 | 15.3508 | 0.8821 | 35 |
| `asymmetric_feedback_strong` | 1.0066 | 7.8900 | 7.8900 | 333.4369 | 4.5391 | 80 |
| `positive_unstable_feedback` | 1.2000 | 35.4180 | 35.4180 | 2387.7818 | 25.0000 | 80 |

## 3. Telemetry Delay & Feedback Oscillation (`B4`)

| Delay | Regime | Terminal | Peak | Cum Exposure | Osc Flips |
| ---: | --- | ---: | ---: | ---: | ---: |
| 0 | `clean_shift` | 0.9999 | 0.9999 | 54.3337 | 0 |
| 0 | `correlated_noise_bias` | 0.3779 | 0.6213 | 28.7631 | 1 |
| 0 | `stale_telemetry_frozen` | 0.1273 | 0.6526 | 16.4637 | 10 |
| 1 | `clean_shift` | 0.2500 | 0.2500 | 14.8333 | 0 |
| 1 | `correlated_noise_bias` | 0.0915 | 0.3092 | 9.0566 | 1 |
| 1 | `stale_telemetry_frozen` | 3.8500 | 10.0000 | 108.6338 | 9 |
| 4 | `clean_shift` | 0.1958 | 0.4888 | 15.3248 | 0 |
| 4 | `correlated_noise_bias` | 0.0084 | 0.3763 | 11.3022 | 3 |
| 4 | `stale_telemetry_frozen` | 0.3293 | 0.7275 | 16.4663 | 2 |
| 8 | `clean_shift` | 3.6370 | 3.6370 | 61.1280 | 5 |
| 8 | `correlated_noise_bias` | 0.5512 | 1.7943 | 41.2602 | 7 |
| 8 | `stale_telemetry_frozen` | 3.9631 | 3.9631 | 73.7378 | 4 |
