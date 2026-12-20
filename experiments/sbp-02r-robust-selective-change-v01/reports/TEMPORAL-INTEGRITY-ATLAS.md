# Temporal Integrity, Reversal & Strict Budget Frontier (`C3` & `C2-04`)

## 1. One-Event Shadow vs Cumulative T=50 Policy Trajectory + Old/New Reversal (`C3`)
| Mechanism | 1-Step Prot Drift | Cum T=50 Drift | Ratio | Reversal Old-Map Disp | Reversal New-Map Err |
|---|---:|---:|---:|---:|---:|
| R02_ordinary_ridge | 0.3030 | 0.3758 | 1.2401x | 1.5679 | 0.4906 |
| R04_exact_dual | 0.0472 | 0.0825 | 1.7466x | 2.0417 | 0.073 |
| R07_robust_socp | 0.2066 | 0.2437 | 1.1793x | 1.7314 | 0.3281 |

## 2. Strictly Budget-Compliant Memory Crossover (`C2-04 / H06R`, zero over-budget arms)
At `1,024 B`, compliant `hybrid_strict_budget` reduces dense `M` to `16x8` (`512 B`) + `3` cache slots (`480 B`) = `992 B <= 1,024 B` (unlike SBP-02 which ran `1,504 B`):

| Budget | Hybrid Alg Bytes | Dense `G02` (`1024 B`) | Sparse Repaired | Hybrid Strict-Budget |
|---:|---:|---:|---:|---:|
| 1024 B | 992 B | 0.6504 | 0.3000 | 0.5046 |
| 2048 B | 1664 B | 0.6558 | 0.6000 | 0.8083 |
| 4096 B | 1664 B | 0.6658 | 1.0000 | 0.8079 |
| 8192 B | 1664 B | 0.6562 | 1.0000 | 0.8046 |
