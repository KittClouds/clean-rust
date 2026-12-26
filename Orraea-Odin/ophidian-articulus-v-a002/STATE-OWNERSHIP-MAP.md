# STATE OWNERSHIP MAP · `S = (K, J, V, A, C, Q, R)`

| Symbol | Component | Exact Struct Fields | Transplant Arms Copying It |
| --- | --- | --- | --- |
| **`K`** | Native donor task knowledge | `Live_Body` (`walsh_ep`, `cap_ep`, `w_bin_acc`) on `N1`; `Reduced_Task_K` (`cnt_a`, `cnt_b`, `cnt_ab`) on `R1` | `T1_COMPLETE`, `T4_TASK_K_ONLY` |
| **`J`** | Relationship utility estimates | `rels[i].{j_sum, j_hat_q4, disc_sum_q4, disc_n_q8}` | `T1_COMPLETE`, `T3_UTIL_ONLY` |
| **`V`** | Viscosity & reconsideration state | `rels[i].{nu, nu_slow, tau, mu_err_q8, last_gain_q4, rel_cred, prod_cnt, unprod_cnt}` | `T1_COMPLETE`, `T2_VISC_ONLY`, `T6_VISC_PLUS_AGE`, `T7_VISC_RESET` (reset), `T8_REL_SHUFFLE` (rotated), `T9_RAND_VISC_MAG` (avg+jitter) |
| **`A`** | Evidence age & pull counts | `rels[i].{age, n_pulls}` | `T1_COMPLETE`, `T5_AGE_ONLY`, `T6_VISC_PLUS_AGE`, `T3_UTIL_ONLY` (`n_pulls` only) |
| **`C`** | Incumbent & selection state | `{active_rel, incumb_rel, last_incumb, err_ema_q8, last_switch_t, coop_severed}` | `T1_COMPLETE` |
| **`Q`** | Pending probe & transport queues | `{in_probe, probe_rel, probe_rem, probe_acc_raw, chip.pipes}` | Cleared at safe quiescent boundary prior to transplant |
| **`R`** | RNG & clock state | `{tick, rng_state}` | Preserved on recipient (exogenous stream paired separately) |

**Boundary safety:** Every transplant executes at a verified quiescent boundary (`in_probe = false`, `probe_rem = 0`), and `T10_SHAM` verifies `T10 == T0` bit-exact on both `R1` and `N1`.
