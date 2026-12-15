# CA-1R STATIC SOURCE BLAST-RADIUS AUDIT (`Stage R0.4`)

- **Immutable `v01` `RESULTS.json` SHA-256:** `dccdb0bf0810ac8193a31cace6007444e0dad4a9c85c21538273e03272c7ce2d` (`MATCH=True`).
- **Immutable `v01` `stage_p4_dim3.py` SHA-256:** `6811bb99a507c54984d78d95e59ae1116bddce75759262a929b3e0bd9e055ece` (`MATCH=True`).

| `v01/src` File | SHA-256 | Static Dependency Finding |
|---|---|---|
| `ca01_closeout.py` | `82750c470a477e60...` | ZERO_DEPENDENCY (no transport L/R recurrence usage) |
| `ca01_common.py` | `234b17b003292678...` | ZERO_DEPENDENCY (no transport L/R recurrence usage) |
| `ca01_freeze_and_run.py` | `30c8748864fc22b4...` | ZERO_DEPENDENCY (no transport L/R recurrence usage) |
| `stage_p0_instrument.py` | `d4f70fbe567179a7...` | ZERO_DEPENDENCY (no transport L/R recurrence usage) |
| `stage_p1_reciprocal.py` | `a21ac246baf0527c...` | ZERO_DEPENDENCY (no transport L/R recurrence usage) |
| `stage_p2_identifiability.py` | `31f7f1a11c64c70d...` | ZERO_DEPENDENCY (no transport L/R recurrence usage) |
| `stage_p3_correction.py` | `5656608281029681...` | SAFE_INDEPENDENT_IMPLEMENTATION (lines 43-46 used Ls[i-1]/Rs[i-1] simultaneous previous-state; 0 disagreements across 15,552 singles & 85,536 pairs) |
| `stage_p4_dim3.py` | `6811bb99a507c549...` | DEFECTIVE_CONSUMER (lines 103-105 evaluated Rs.append(inv(Ls[-1])) -> inv(L_i) instead of inv(L_{i-1}), consumed ONLY at lines 129-130 distributed audit u1_red/u1_ind) |

## Subsystem Verification inside `v01/src/stage_p4_dim3.py`
- **Unaffected subsystems (verified statically, zero read of `Ls`/`Rs`):** Acquisition fitting (`acq`, L48-51), centralized solve (`cent`, L55-58), donor-off eval (`donor_off_ok`, L70-80), wrong-anchor propagation (`hats`, L83-87), authorized correction (`corr`, L89-92), partial-rank counts (`partial_counts`, L95-98), and `K=8` acquisition/retention/wrong-anchor/correction (`d8_res`).
- **Affected subsystem:** Strictly `_run_d3_episode_chain` distributed audit transport lines 129-130 (`u1_red/v1_red`, `u1_ind/v1_ind`). Note `K=8` `audit_sets_ok` was not summarized in `depth8_summary` in v01 and `K=8` is NOT rerun under CA-1R.
