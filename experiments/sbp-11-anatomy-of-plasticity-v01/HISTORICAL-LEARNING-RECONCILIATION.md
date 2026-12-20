# HISTORICAL LEARNING RECONCILIATION (`Stage 0`)

Parent expeditions (`DH-04`, `QREAL`, `SBP-01`, `SBP-10R`) verified on disk unmodified.

## 1. Reopened Historical Artifacts & Checksums
| Source | Present | Bytes | SHA-256 Prefix | Scientific Boundary Inherited |
|---|---|---:|---|---|
| `DH-04` | `True` | `5154` | `03fcc1a26f15f1b7...` | Reversal `31.52% -> 38.19%` (`old=61.81%`, `q=0.654`) = partial erasure, NOT acquisition |
| `QREAL` | `True` | `1075` | `d3a522ad2d9ed9ca...` | `9/9` representation & weight oracles `0.000/100%` vs `native 256` `0.292–0.341` error = adaptive reachability problem |
| `SBP-01` | `True` | `10897` | `465751f6701a1494...` | Plasticity gained on `rule_change` (`0.4410 -> 0.7812`) while harming stale (`0.9028 -> 0.7778`) & corrupt (`0.9375 -> 0.8438`) |
| `SBP-10R` | `True` | `26807` | `4775eeb60de4e649...` | Camp IV benchmark baseline (`HOLD`); SHA-256 seeding discipline replaces salted `hash()` |

## 2. Public ABI & Stream Isolation Qualification
- **Forbidden Latent Fields Blocked:** `True` (`14` fields)
- **SHA-256 Deterministic Seeding:** replay_match=`True`, stream_distinct=`True`
- **Constraint Check:** Zero query labels or evaluation-time weight updates allowed in primary inference; missing feedback remains `None` (no fake `0.0`).
