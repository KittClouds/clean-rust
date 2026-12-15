# THE ALGEBRA OF ACQUIRED CAPABILITY (`Stage A`, `A1`–`A6`)

## 1. Dual Exact Finite-State Verification (`Moore == BFS`, `0` Violations)
| World | Reachable States | Equivalence Classes | Quotient Violations | Witness Max Len | Key Finding |
|---|---:|---:|---:|---:|---|
| `A1_lookup_vs_rule` | `8` | `6` | `0` | `3` | Lookup succeeds on seen `QUERY_SEEN_1`, fails on novel `QUERY_NOVEL_3` (`RULE` succeeds once rank=2) |
| `A2_A5_joint_io_equivalence` | `6` | `3` | `0` | `1` | Bank selector (`BANK`) & updated coefficient map (`WT_P`) collapse to identical Moore quotient (`3` classes) |
| `A6_partial_erasure_three_probes` | `6` | `5` | `0` | `1` | `OLD:0,NEW:0,PROT:1` (partial erasure) cleanly distinct from `OLD:0,NEW:1,PROT:1` (acquired) and `PROT:0` (broken) |

## 2. Exact `A3` Parity Identifiability Highlight
- Reference `d=4, r=2`: `N_compatible=4`, `P_determined=0.2500`, **`optimal_expected_accuracy=0.6250`** (full uniform space `(0, 1)^4` incl `0`; nonzero `(0, 1)^4 \ {0}` = `0.6000`). Verified identical across canonical, permuted & invertible transforms.

## 3. Exact `A4` Finite Scalar Reachability (`p in {-2,-1,0,1,2}`, `p0=0`, Targets `{-2,+2}`)
| Update Rule | `T=0` | `T=2` | `T=4` | `-2` Representable Yet Unreachable |
|---|---|---|---|---|
| `positive_only` | `[0]` | `[0, 1, 2]` | `[0, 1, 2]` | `True` |
| `signed_clipped` | `[0]` | `[-2, 0, 2]` | `[-2, -1, 0, 1, 2]` | `False` |
| `public_twin_ambig` | `[0]` | `[2]` | `[2]` | `True` |
| `privileged_oracle` | `[0]` | `[-2, 0, 2]` | `[-2, -1, 0, 1, 2]` | `False` |
