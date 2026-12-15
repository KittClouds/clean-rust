# COMPOSITION-CLOSURE-LEDGER · FIREFLY X (`SBP-08 Stage A`)

| World | Q_min <= Reach <= Product | Quotient Violations | Notes |
| --- | --- | ---: | --- |
| `A1` | `4 <= 4 <= 4` (True) | 0 | Exact additive product: 4 reachable = 4 behavioral classes. |
| `A2` | `2 <= 2 <= 4` (True) | 0 | Reachability invariant collapses 4 -> 2 classes (below bit-additivity). |
| `A2_broken` | `4 <= 4 <= 4` (True) | 0 | Independent toggle breaks xA==xB, exposing 2 forbidden states. |
| `A3_ref` | `4 <= 8 <= 8` (True) | 0 | Latent bit a unobservable in isolated product -> 8 states collapse to 4 classes. |
| `A3_exp` | `8 <= 8 <= 8` (True) | 0 | Conditional flip distinguishes hidden a via suffix (TOGGLE_B?), COND_FLIP, READ_X -> expands 4 -> 8 classes. |
| `A3_pub` | `8 <= 8 <= 8` (True) | 0 | All 8 classes reachable and distinguishable without oracle when SET_A_1 is public. |
| `A4` | `6 <= 6 <= 6` (True) | 0 | Full Q=(xB,z) closes with 6 classes / 0 violations; omitting z breaks closure on 12 reachable pairs. |
| `A5` | `8 <= 8 <= 8` (True) | 0 | B(A(0))=2 != A(B(0))=1; [B,A] shift verified=True. Sequential noncommutativity != synergy. |
| `A5_comm_ctrl` | `4 <= 4 <= 4` (True) | 0 | Exact commutation AB==BA across all Z_8 verified: True. |
| `A7_unchecked` | `13 <= 78 <= 78` (True) | 0 | valid_live=True, deliv_stale=True, race_stale=True, unseen_glob_stale=True |
| `A7_prepare_only` | `25 <= 78 <= 78` (True) | 0 | valid_live=True, deliv_stale=True, race_stale=True, unseen_glob_stale=True |
| `A7_commit_verify` | `11 <= 46 <= 46` (True) | 0 | valid_live=True, deliv_stale=False, race_stale=False, unseen_glob_stale=True |
| `A7_atomic_cas` | `11 <= 46 <= 46` (True) | 0 | valid_live=True, deliv_stale=False, race_stale=False, unseen_glob_stale=True |
| `A7_serialized` | `6 <= 46 <= 46` (True) | 0 | valid_live=True, deliv_stale=False, race_stale=False, unseen_glob_stale=True |
