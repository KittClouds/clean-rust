# DMO-00A Results

- **Status:** `COMPLETE — ALL ORACLE & DETERMINISM GATES PASS` (`proposed` · `HOLD` · `ai_only_self_audit`)
- **Binary:** `C:\orraea-odin-target\developmental-memory-observatory-v01\dmo_00a.exe` (`513,024` B)
- **Hygiene:** `float_hits=0 do_hits=0 div_hits=0 mod_hits=0`
- **Unit Tests:** `4/4 PASS` in `5.14 ms` (memory-tracking enabled, `0` leaks)
- **Dual-Run Determinism:** `run1` (`248 ms`) == `run2` (`260 ms`) excluding `elapsed_ms`; `final_chain_root = 996fa0c19210ea70`
- **Oracle:** `all_oracle_checks_pass = true` (`10/10` crucible gates)

## Summary by Crucible

### M0 · Reachable Memory Census (`22` rows)
- Negative control `neg_ctrl_unreachable` (countdown-8 + 2 planted unreachable unique-output states): `phys = 11`, `reach = 9`, `obs = 2`, `dyn = 9`. Unreachable outputs (`777`, `999`) are cleanly excluded.

### M1 · Observational Quotients (16-bit register, `65,536` states)
| Quotient | Exact Classes | Reported `log2` Bits |
|---|---:|---:|
| `Q_full` (identity) | `65,536` | `16.0000` |
| `Q_agg` (popcount) | `17` | `4.0875` |
| `Q_coord` (low nibble) | `16` | `4.0000` |
| `Q_rel` (MSB XOR LSB) | `2` | `1.0000` |
| `Q_agg + Q_coord` | `208` | `7.7004` |

`refine_mono_ok = true` (checked exhaustively over all 256 8-bit states; `208` independently confirmed in Python).

### M2 · Developmental Information Spectra (`6` families)
| Family | Reach | `k=0` | `dyn` | `|M/~_k|` Trajectory | Earliest Witness |
|---|---:|---:|---:|---|---|
| `shift_reg_8` | `256` | `2` | `256` | `[2, 4, 8, 16, 32, 64, 128, 256]` | `(s0, s64, k=1, len=1, o=0/1)` |
| `countdown_16` | `17` | `2` | `17` | `[2, 3, ..., 17]` | `(s1, s2, k=1, len=1, o=1/0)` |
| `eq_pred_learners_128` | `256` | `129` | `256` | `[129, 256]` (128 pre-states share `o=0`, split to 128 at `k=1`) | `(s0, s1, k=1, len=1, o=1/2)` |
| `reset_constant` | `1` | `1` | `1` | `[1]` | none |
| `delayed_transducer_5` | `5` | `2` | `5` | `[2, 3, 4, 5]` (stabilizes at `k=3`) | `(s0, s3, k=1, len=1, o=0/1)` |
| `plasticity_reg_8` | `8` | `2` | `8` | `[2, 4, 6, 8]` | `(s0, s6, k=1, len=1, o=1/0)` |

### M3 · Exact Information Accounting (`identity_err = 0.0` on all 6)
| Mechanism | `H(X)` | `I(X;Y)` | `I(X;M'|Y)` | `L = H(X|Y,M')` | `m_changed` |
|---|---:|---:|---:|---:|---:|
| `COPY_A` | `2.0` | `1.0` | `1.0` | `0.0` | `0` |
| `MOVE_A` | `2.0` | `1.0` | `1.0` | `0.0` | `4` |
| `READ_A_ERASE_B` | `2.0` | `1.0` | `0.0` | `1.0` | `4` |
| `ERASE_BOTH` | `2.0` | `0.0` | `0.0` | `2.0` | `6` |
| `SCRAMBLE_B_NOKEY` | `2.0` | `1.0` | `0.0` | `1.0` | `4` |
| `SCRAMBLE_B_KEY` | `2.0` | `1.0` | `1.0` | `0.0` | `4` |

### M4 · Accessibility Topology
| World | `max_cls` | `min_probes` | `pairs` | `triple` | `AB` | `BA` | `sub_mask` |
|---|---:|---:|---|---|---|---|---|
| `W0_INDEPENDENT` | `4` | `2` | `true` | `false` (2b) | `true` | `true` | `0b1110` (`14`) |
| `W1_DESTRUCTIVE` | `2` | `1` | `false` | `false` (2b) | `false` | `false` | `0b0110` (`6`) |
| `W2_ORDERED` | `4` | `2` | `true` | `false` (2b) | `true` | `false` | `0b1110` (`14`) |
| `W3_HOLLOW_TRI` | `4` | `2` | `true` | `false` (3b) | `true` | `true` | `0b1111110` (`126`) |

### M5 · Permutation Transplant (order 8, `8! = 40,320`)
- `P0_ORIG_EXP`: `64/64`, `proc_bytes = 8`
- `P1_VIRG_VIRG`: `8/64`, `proc_bytes = 0`
- `P2_VIRG_EXP`: `64/64`, `recon_len = 0`, `proc_bytes = 0` (direct use, zero decode)
- `P3_ALT_EXP`: `64/64`, `recon_len = 0`, `proc_bytes = 0`
- `P4_ALT_SCRAM`: `8/64` (unaligned coordinate remap)
- `P5_ALT_UNREL`: `0/64`
- `P6_ALT_ALIGN`: `64/64` (aligned interface, `M` untouched)

### M6 · Exact `GL(n, F_2)` Alignment & Centralizer Equivalence
- `|GL(3, F_2)| = 168`, `|GL(4, F_2)| = 20,160`.
- `n = 3` (`M = 0b110_001_010`, single $3 \times 3$ Jordan block for `lambda = 1`): direct `2/8`, known `8/8`, blind `8/8` (`168` evals), mismatch control `I` `2/8` (`0/168` conjugacy hits).
- Exact centralizer / alignment equivalence class size `= 4` (independently confirmed in Python). Blind search returned `exact_g = false` while achieving `8/8` — concrete demonstration of non-uniqueness up to centralizer coset.
- Held-out `n = 4`: direct `4/16`, aligned `16/16`.

### M7 · Amputation Scaling & Redundant Subset Deletion
- Exact `t_* = sqrt(ab)` and `Delta_max = (sqrt(b)-sqrt(a))/(2(sqrt(b)+sqrt(a)))` match across all `8` non-degenerate `(a, b)` pairs (`max d_err = 1e-6`, `1` ppm integer rounding; `t_err = 0.0`!).
- Redundant dual-counter control: `del_r1 = (0, 0)`, `del_r2 = (0, 0)`, `del_both = (0, 3501951)` (zero immediate loss, complete future learning loss only on dual deletion).

### M8 · Plasticity Recovery Reachability
| System | `R_state` | `R_func` | `R_dev` | `ord_only` |
|---|---|---|---|---|
| `SELF_HEALING` | `true (d=1)` | `true (d=1)` | `true (d=1)` | `true` |
| `SHOCK_UNLOCK` | `true (d=1)` | `true (d=1)` | `true (d=1)` | `false` |
| `ALT_COMPENSATED` | `false (d=-1)` | `true (d=1)` | `true (d=2)` | `true` |
| `ABSORBING_LOSS` | `false (d=-1)` | `false (d=-1)` | `false (d=-1)` | `false` |

### M9 · Beneficial Forgetting (mean cumulative `|p_t - p*_t|`, lower better; ALL `p_0 = 500,000` ppm)
| Arm | `STAT` | `ABR` | `GRAD` | `REC` | `HELD` | `fid_dev` |
|---|---:|---:|---:|---:|---:|---:|
| `D0_ORIG_200` | `3,083` | `57,929` | `32,493` | `101,441` | `79,444` | `0` |
| `D1_REDUCED_8` | `9,212` | `40,471` | `34,913` | `92,020` | `71,029` | `18,732` |
| `D2_INCREASED_800` | **`1,100`** | `69,201` | `32,143` | `101,980` | `81,084` | `6,517` |
| `D3_FIXED_ALPHA` | `25,697` | `20,183` | `26,187` | **`31,913`** | **`27,469`** | `55,797` |
| `D4_FORGET_DECAY` | `14,461` | **`14,597`** | **`21,869`** | `55,514` | `35,669` | `38,090` |
| `D5_CONTRA_SENS` | `3,083` | `57,929` | `32,493` | `101,351` | `79,443` | `74` |
| `D6_RAND_PERT` | `4,469` | `53,303` | `32,735` | `100,193` | `77,739` | `4,486` |

## Bounded Counterexample Discovery Engine
All `6/6` witness targets found within explicit caps (`512` 6-state FSMs, `256` 2-bit probe tables):
- `hidden_development`: `found=true`, `tested=512`, `wit_k=1`, `dyn=4`, `seed=9e3779ba50a67c16`
- `delayed_divergence`: `found=true`, `tested=512`, `stab_horizon=4`, `dyn=6`, `seed=850d3ff52d32b830`
- `incompatible_acq`: `found=true`, `tested=10`, `wit_k=2`, `dyn=4`, `seed=8ff34786256b6cbe`
- `redundant_plasticity`: `found=true`, `tested=4`, `wit_k=1`, `dyn=2`, `seed=0000000000007777`
- `dev_compensation`: `found=true`, `tested=512`, `wit_k=1`, `dyn=6`, `seed=e6d5c63bade83c1b`
- `beneficial_forgetting`: `found=true`, `tested=7`, `wit_k=1`, `dyn=7`, `seed=0000000000009900`
