# HISTORICAL-SEAM-RECONCILIATION · FIREFLY XII (`SBP-10 Stage 0`)

## 1. Stage 0A — Recovered `R6_sparse_exact` Trajectories (`K=8, 4 KiB`)

| Horizon T | R6 Sparse (`1152 B`) Joint | R3 Unified (`1824 B`) Joint | R9 FSP (`1824 B`) Joint | R1 Dup (`2880 B`) Joint | R6 Peak Prot Dmg |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00 |
| 10 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00 |
| 100 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00 |
| 500 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00 |

## 2. Stage 0B — Matched Scaled Crossover (`Sparse Exact` vs `FSP / Unified` at `2 KiB`)

| K | Sparsity | Overlap | Sparse B | FSP/Unified B | Dup B | Lowest-Byte Fit at 2 KiB |
| ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 4 | 0.1 | 0.0 | 656 | 864 | 1504 | `M0_sparse_exact` |
| 4 | 0.1 | 0.6 | 656 | 928 | 1504 | `M0_sparse_exact` |
| 4 | 0.5 | 0.0 | 736 | 864 | 1504 | `M0_sparse_exact` |
| 4 | 0.5 | 0.6 | 736 | 928 | 1504 | `M0_sparse_exact` |
| 4 | 1.0 | 0.0 | 896 | 864 | 1504 | `M1_compact_fsp` |
| 4 | 1.0 | 0.6 | 896 | 928 | 1504 | `M0_sparse_exact` |
| 8 | 0.1 | 0.0 | 720 | 1120 | 2368 | `M0_sparse_exact` |
| 8 | 0.1 | 0.6 | 720 | 1184 | 2368 | `M0_sparse_exact` |
| 8 | 0.5 | 0.0 | 960 | 1120 | 2368 | `M0_sparse_exact` |
| 8 | 0.5 | 0.6 | 960 | 1184 | 2368 | `M0_sparse_exact` |
| 8 | 1.0 | 0.0 | 1280 | 1120 | 2368 | `M1_compact_fsp` |
| 8 | 1.0 | 0.6 | 1280 | 1184 | 2368 | `M1_compact_fsp` |

## 3. Stage 0C — Trajectory Metric Repair (`d[t]` Transient Drift Fixture)

- `terminal_damage = d[T] = 0.00`, `peak_damage = max d[t] = 2.40`, `cumulative_exposure = sum d[t] = 12.10` (`strictly_distinct=True`).

## 4. Stage 0D & 0E — Historical Controls & Instrument Receipts

- Parent hashes intact: `SBP-09 RESULTS.json = b5a74e42ba37a3657955688fd10b2e0b849aa08332ce4b5f4a91fe2aba741618`, `SBP-08 RESULTS.json = 49275aad06a127c05a2ba8beeae10ec0a074e4145bd7e5e7d78a3e2e3d6787e6`.
- Preserved VII `W07` (`naive 937.08 / cost-aware 220.73 / fixed 84.87`), X `X-C6` failed (`+0.0236`), XI conflicting cliff (`0.3683 joint / 0.5665 cov / +0.0381 util`), and `DH07R` distinction.
- Forbidden latent fields blocked: `12/12` (`True`), arm-order invariant: `True`.
