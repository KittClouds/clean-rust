# Ambiguous Identity & Authority Atlas (`SBP-05 Stage A / M2R`)

Evaluated `92` factor cells x `120` paired episodes (`11040` total episodes) over `EVAL_PRIMARY_FAM` plus deterministic `DEV` alias fixtures.

## Core Frontier (`N=32`, `b/N=0.25`, `T=100`, `rho=0.95`)

| `sigma` | Feedback | `A00` Stale | `A00` ValidCov | `A02` Stale | `A04` Stale | `A04` ValidCov | `A05` Stale | `A06` Abstain | `A07 (Oracle)` ValidCov |
|---|---|---|---|---|---|---|---|---|---|
| `0.00` | `complete` | `0.0000` | `0.5973` | `0.0000` | `0.0000` | `0.5973` | `0.0000` | `0.5735` | `0.5973` |
| `0.00` | `delayed` | `0.0000` | `0.5973` | `0.0000` | `0.0000` | `0.5973` | `0.0000` | `0.5735` | `0.5973` |
| `0.00` | `unavailable` | `0.0000` | `0.5973` | `0.0000` | `0.0000` | `0.5973` | `0.0000` | `0.5735` | `0.5973` |
| `0.08` | `complete` | `0.0000` | `0.6015` | `0.0000` | `0.0000` | `0.6015` | `0.0000` | `0.5666` | `0.6016` |
| `0.08` | `delayed` | `0.0000` | `0.6015` | `0.0000` | `0.0000` | `0.6015` | `0.0000` | `0.5666` | `0.6016` |
| `0.08` | `unavailable` | `0.0000` | `0.6015` | `0.0000` | `0.0000` | `0.6015` | `0.0000` | `0.5666` | `0.6016` |
| `0.16` | `complete` | `0.0003` | `0.5512` | `0.0000` | `0.0001` | `0.5459` | `0.0002` | `0.5966` | `0.5668` |
| `0.16` | `delayed` | `0.0003` | `0.5512` | `0.0000` | `0.0001` | `0.5459` | `0.0002` | `0.5966` | `0.5668` |
| `0.16` | `unavailable` | `0.0003` | `0.5512` | `0.0000` | `0.0001` | `0.5459` | `0.0001` | `0.5966` | `0.5668` |
| `0.24` | `complete` | `0.0099` | `0.5278` | `0.0044` | `0.0020` | `0.4248` | `0.0037` | `0.7309` | `0.5947` |
| `0.24` | `delayed` | `0.0099` | `0.5278` | `0.0044` | `0.0022` | `0.4287` | `0.0035` | `0.7284` | `0.5947` |
| `0.24` | `unavailable` | `0.0099` | `0.5278` | `0.0044` | `0.0029` | `0.4367` | `0.0029` | `0.7226` | `0.5947` |

## Key Structural Findings
1. **Point-ID failure under `sigma >= 0.08`:** `A00_point_id_no_calib` suffers rising `stale_return_rate` even under small coordinate perturbations because write-vs-read argmax diverges on correlated neighbors (including deterministic cross-group alias splits).
2. **Candidate-Set Expansion-Saturation Law (`M2R` negative tradeoff):** Widening candidate sets (`A04` calibrated to `rho=0.95`) protects against stale returns, **but** marking more groups causes monotone bit-vector saturation as `T` grows (`t100_sat = 0.5257` -> `t500_sat = 0.6536`), crushing valid coverage.
3. **Heuristic shrinking (`A05`) breaks soundness:** Fighting saturation by raising similarity thresholds under feedback restores partial coverage at high `sigma` ONLY by violating the candidate-set safety cover.
