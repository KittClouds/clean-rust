# Authority-Memory Compression Atlas (`Stage B`)

## 1. Analytical Bound & Crossover Parity (`B1`, `B2`, `B3`)
- `N=8, b=2, m=4`: analytic crossover `p* = 0.370039`; at `p=0.05`, `(1-0.05)^3 = 0.857375` vs fixed slots `0.25`; at `p=0.50`, `0.125` `< 0.2500`.
- Exhaustive `2^8 = 256` states exact parity verified cleanly (`stale_resurrect_all = 0.0` across all sound arms).

## 2. Independent Bernoulli Supersession (`N = 128`, `120` paired eps/cell, Zero Stale Across Sound Arms)
| `b/N` | `p` | Sum Bytes | GroupOR Cov | Bloom Cov | FixedSlots (ratio) | SparseList (eq bytes) | Gate (`>=+0.05` & eq bytes) |
|---:|---:|---:|---:|---:|---:|---:|:---:|
| 0.125 | 0.01 | 10 B | 0.9312 | 0.8702 | 0.1248 | 0.9667 (ovf 0.03) | True |
| 0.125 | 0.05 | 10 B | 0.6935 | 0.6118 | 0.1247 | 0.1250 (ovf 0.88) | True |
| 0.125 | 0.2 | 10 B | 0.2242 | 0.1801 | 0.1266 | 0.0000 (ovf 1.00) | True |
| 0.125 | 0.5 | 10 B | 0.0052 | 0.0084 | 0.1262 | 0.0000 (ovf 1.00) | False |
| 0.125 | 0.8 | 10 B | 0.0000 | 0.0000 | 0.1316 | 0.0000 (ovf 1.00) | False |
| 0.25 | 0.01 | 12 B | 0.9715 | 0.9572 | 0.2498 | 0.9917 (ovf 0.01) | True |
| 0.25 | 0.05 | 12 B | 0.8614 | 0.6777 | 0.2514 | 0.2583 (ovf 0.74) | True |
| 0.25 | 0.2 | 12 B | 0.5045 | 0.4605 | 0.2490 | 0.0000 (ovf 1.00) | True |
| 0.25 | 0.5 | 12 B | 0.1196 | 0.1046 | 0.2501 | 0.0000 (ovf 1.00) | False |
| 0.25 | 0.8 | 12 B | 0.0053 | 0.0047 | 0.2555 | 0.0000 (ovf 1.00) | False |
| 0.5 | 0.01 | 16 B | 0.9882 | 0.9837 | 0.4997 | 1.0000 (ovf 0.00) | True |
| 0.5 | 0.05 | 16 B | 0.9514 | 0.9080 | 0.5003 | 0.5917 (ovf 0.41) | True |
| 0.5 | 0.2 | 16 B | 0.8067 | 0.7111 | 0.5017 | 0.0000 (ovf 1.00) | True |
| 0.5 | 0.5 | 16 B | 0.4870 | 0.4239 | 0.4985 | 0.0000 (ovf 1.00) | False |
| 0.5 | 0.8 | 16 B | 0.1868 | 0.1660 | 0.5118 | 0.0000 (ovf 1.00) | False |

## 3. Clustered Supersession Advantage (`N=128, b/N=0.25`)
| `b/N` | `p` | GroupOR Cov | FixedSlots Cov | Gate Passed |
|---:|---:|---:|---:|:---:|
| 0.25 | 0.01 | 0.9739 | 0.2496 | True |
| 0.25 | 0.05 | 0.8810 | 0.2517 | True |
| 0.25 | 0.2 | 0.7721 | 0.2469 | True |
| 0.25 | 0.5 | 0.9476 | 0.2541 | True |
| 0.25 | 0.8 | 0.7728 | 0.2341 | True |
