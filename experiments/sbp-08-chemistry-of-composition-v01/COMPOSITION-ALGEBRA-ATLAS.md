# COMPOSITION-ALGEBRA-ATLAS · FIREFLY X (`SBP-08 Stage A`)

Dual exact verification (`Moore partition refinement` + `Pairwise distinguishing BFS`) matched across 100% of finite worlds (`0` quotient closure violations).

## 1. Exact Finite State/Quotient Atlas (`A1`..`A5`, `A7`, `A8`)

| World | Reachable | Moore Classes | BFS Classes | N_A*N_B*N_Z | Dual Match | Live | Key Behavior |
| --- | ---: | ---: | ---: | ---: | --- | --- | --- |
| `A1` | 4 | 4 | 4 | 4 | True | True | Exact additive product: 4 reachable = 4 behavioral classes. |
| `A2` | 2 | 2 | 2 | 4 | True | True | Reachability invariant collapses 4 -> 2 classes (below bit-additivity). |
| `A2_broken` | 4 | 4 | 4 | 4 | True | True | Independent toggle breaks xA==xB, exposing 2 forbidden states. |
| `A3_ref` | 8 | 4 | 4 | 8 | True | True | Latent bit a unobservable in isolated product -> 8 states collapse to 4 classes. |
| `A3_exp` | 8 | 8 | 8 | 8 | True | True | Conditional flip distinguishes hidden a via suffix (TOGGLE_B?), COND_FLIP, READ_X -> expands 4 -> 8 classes. |
| `A3_pub` | 8 | 8 | 8 | 8 | True | True | All 8 classes reachable and distinguishable without oracle when SET_A_1 is public. |
| `A4` | 6 | 6 | 6 | 6 | True | True | Full Q=(xB,z) closes with 6 classes / 0 violations; omitting z breaks closure on 12 reachable pairs. |
| `A5` | 8 | 8 | 8 | 8 | True | True | B(A(0))=2 != A(B(0))=1; [B,A] shift verified=True. Sequential noncommutativity != synergy. |
| `A5_comm_ctrl` | 4 | 4 | 4 | 4 | True | True | Exact commutation AB==BA across all Z_8 verified: True. |
| `A7_unchecked` | 78 | 13 | 13 | 78 | True | True | valid_live=True, deliv_stale=True, race_stale=True, unseen_glob_stale=True |
| `A7_prepare_only` | 78 | 25 | 25 | 78 | True | True | valid_live=True, deliv_stale=True, race_stale=True, unseen_glob_stale=True |
| `A7_commit_verify` | 46 | 11 | 11 | 46 | True | True | valid_live=True, deliv_stale=False, race_stale=False, unseen_glob_stale=True |
| `A7_atomic_cas` | 46 | 11 | 11 | 46 | True | True | valid_live=True, deliv_stale=False, race_stale=False, unseen_glob_stale=True |
| `A7_serialized` | 46 | 6 | 6 | 46 | True | True | valid_live=True, deliv_stale=False, race_stale=False, unseen_glob_stale=True |

## 2. Complementary Information Null Control (`A6` Fair XOR)

- `I(Y; A) = 0.0 bits`, `I(Y; B) = 0.0 bits`, `I(Y; A,B) = 1.0 bits`.
- Accuracy: `neither=0.50`, `A_only=0.50`, `B_only=0.50`, `simple_XOR=1.00`, `unified_exact=1.00`.
- Factorial accuracy interaction: `+0.50`; **architectural gain vs unified/simple XOR: `+0.00`**.

## 3. Authority Race & Atomicity Interleaving Table (`A7`)

| Policy | Reachable | Classes | Live Valid Commit | Delivered Stale Reachable | Prepare-Revoke Race | Unseen Invalidation Twin |
| --- | ---: | ---: | --- | --- | --- | --- |
| `unchecked` | 78 | 13 | True | True | True | True |
| `prepare_only` | 78 | 25 | True | True | True | True |
| `commit_verify` | 46 | 11 | True | False | False | True |
| `atomic_cas` | 46 | 11 | True | False | False | True |
| `serialized` | 46 | 6 | True | False | False | True |

## 4. Circular Assume-Guarantee Deadlock Check (`A8`)

- Broken circular assume-guarantee fixture properly flagged as non-live (`all_states_live=False`, `circular_deadlock_caught=True`).
