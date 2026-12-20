# SHARED-AUTHORITY-LIFECYCLE-ATLAS · FIREFLY XI (`SBP-09 Stage D`)

Independent ghost-state authority verification over `18`-event D1/D2/D4 trace + exhaustive `D3` interleaving automaton.

## 1. Write Permission & Consistency Models (`D2` & `D4`)

| Model | Valid Cov | Known-Stale | Global-Stale (D4) | Dups | Unauth | Resurrect | Canonical Ok | Hist Ok | Bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- | ---: |
| `unrestricted_shared_write` | 1.0000 | 4 | 6 | 0 | 1 | 1 | False | False | 16 |
| `read_only_common` | 0.3333 | 0 | 0 | 0 | 0 | 0 | False | False | 24 |
| `scoped_write_permissions` | 1.0000 | 4 | 5 | 0 | 0 | 1 | True | False | 24 |
| `versioned_atomic_direct` | 1.0000 | 0 | 1 | 0 | 0 | 0 | True | True | 32 |
| `fixed_copy_on_write` | 1.0000 | 0 | 1 | 0 | 0 | 0 | True | True | 48 |
| `duplicated_write_through` | 1.0000 | 0 | 1 | 0 | 0 | 0 | True | True | 96 |
| `exact_delivered_replay` | 1.0000 | 0 | 1 | 0 | 0 | 0 | True | True | 512 |

## 2. Exhaustive Prepare-Revoke-Rollback-Commit Automaton (`D3`)

- Reachable states: `60`, Moore==BFS classes: `21`, dual exact match: `True`, quotient violations: `0`.
- `known_stale_reachable = False`, `valid_commit_live = True`, `global_stale_reachable_unseen = True`.
