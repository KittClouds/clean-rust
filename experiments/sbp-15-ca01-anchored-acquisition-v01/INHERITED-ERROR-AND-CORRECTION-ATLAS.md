# INHERITED ERROR AND CORRECTION ATLAS (`Stage P3`)

- **Wrong-Anchor Propagation (`P3.1`):** `6480` cases (`1,296 x 5`) — `6480/6480` have all 4 standalone maps wrong WHILE `6480/6480` maintain exact composite consistency (`Mhat_i Mhat_prev == Pi`).
- **Integrity Schedule (`Tick 0..9` across `216` distinct chains):** Contradiction empty sets `216/216`, integrity violations = `0` (duplicate=0 mutation, stale gen=0 resurrection, valid NOOP=0 numeric mutation, unaffected `M_ind = I` preserved `216/216`).

| Comparator | M0 Exact | M1 Exact | M2 Exact | M3 Exact | M_ind Preserved | Unsafe Post-Inval | Mean Ops |
|---|---:|---:|---:|---:|---:|---:|---:|
| C0_unchecked | 0 | 0 | 0 | 0 | 216 | 216 | 0.0 |
| C1_inval_only | 0 | 0 | 0 | 0 | 216 | 0 | 0.0 |
| C2_full_replay | 216 | 216 | 216 | 216 | 216 | 0 | 32.0 |
| C3_dep_repair | 216 | 216 | 216 | 216 | 216 | 0 | 24.0 |
| C4_central_refit | 216 | 216 | 216 | 216 | 216 | 0 | 24.0 |
