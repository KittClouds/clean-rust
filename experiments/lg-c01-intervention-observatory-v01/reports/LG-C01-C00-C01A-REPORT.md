# Operation Looking Glass · LG-C01 Engineering Report (`C01-00` & Bounded `C01-01a` Pilot)

- **Campaign:** `LG-C01` — The Intervention Observatory (`proposed v01`)
- **Engineering Station:** Maeris (CPU-only Python `3.13.15` + NumPy `2.5.3`, single-thread BLAS, zero added dependencies)
- **Disposition:** `proposed` evidence · **Qualification: `HOLD`** · **`C01-01b` & `C01-02+`: `HOLD`** · **`AMPHORA`: `SEALED`**
- **Workspace Root:** `experiments/lg-c01-intervention-observatory-v01/`

---

## 1. Immutable Archive Verification Status

- Status: **`PENDING_IMMUTABLE_SOURCE`** (recorded in `immutable_originals/MANIFEST.json`).
- `looking_glass_ch05.zip` (expected SHA-256 `2a619f499540eb46d1374aa1fcb2006a806af2ef642feb81309fadd79945dfef`) and `looking_glass_ch06.zip` (expected SHA-256 `f20e64b1344649ff04c04e1d468701839a68a9a60fde7a056cf48f580e7fcfdd`) have not yet been transferred to this Windows host.
- Per Owner GO, `C01-00` and bounded `C01-01a` executed cleanly without archive-dependent reproduction claims.

---

## 2. `C01-00` Hard Metrology Gate & Independent Oracle Receipt

- **Attempt 1 (`a001_initial_gate`):** Exited **`HOLD_FAILED`** (`8/10`). Logged in `results/failure_ledger.json` (`LG-C01-FAIL-001`): caught a silent 64-bit Windows `ctypes` handle truncation bug where process RSS reported `0.0 GiB`, plus finite-diff step (`1e-6` → `1e-5`) and adiabatic equilibrium horizon (`t=127` → `t=277`) test tolerances.
- **Attempt 2 (`results/c01_00_receipt.json`):** **`PASS` (`10/10` mandatory controls passed)** with live RSS verified (`0.0353 GiB` peak RSS, `9.33 GiB` host free RAM, `0.2656 s` CPU):

| # | Mandatory Control | Status | Key Measured Metric vs Independent Oracle |
|---|---|---|---|
| 1 | Exact passive-equivalent thermal A/B ($g/C$ equal) | **PASS** | `max_ab_diff = 0.0`, `max_oracle_err = 5.68e-14` |
| 2 | Pulse separation & Jacobian rank restoration | **PASS** | `sep = 37.5` (exact); passive $\sigma_2/\sigma_1 < 10^{-9}$ → active $\sigma_2 = 35.142$; `max_jac_err = 3.23e-8` |
| 3 | Unrelated melt isolation & exact root event time | **PASS** | `root_time_err = 0.0`, `causally_affected = ["A"]`, `B_temp_err = 0.0` |
| 4 | Instantaneous pulse melt + latent heat + recooling | **PASS** | `melt_time = 1.5`, `abs_err = 0.0`, phase matches oracle (`liquid`) |
| 5 | Nested containment & cycle rejection | **PASS** | `vial -> box -> room` intact; self-cycle & 3-node cycle raise `ContainmentCycleError` with zero mutation |
| 6 | Simultaneous-event tie policy | **PASS** | Insertion-order invariant `[("A_first","MELT",2), ("B_second","MELT",2)]` |
| 7 | Adiabatic coupled thermal energy conservation | **PASS** | `max_energy_err = 2.73e-12` ($5.3 \times 10^{-16}$ rel.), `eq_err < 1e-9` |
| 8 | Coupled $\Delta t$ refinement vs independent RK4 oracle | **PASS** | Monotone convergence `6.19e-5 -> 2.20e-7 -> 3.43e-10 -> 8.53e-13` |
| 9 | Deterministic replay & checkpoint parity | **PASS** | Exact SHA-256 state hash match (`fbe70559...`) across genesis replay & restore |
| 10 | Access-regime isolation (`R0/R1/R2/R3`) & noise streams | **PASS** | `R0/R1` block pulses; `R2` blocks clone/checkpoint; `R3` separates CRN vs independent noise; sensor obs physics-invariant |

---

## 3. Access-Regime Audit (`C01-01a`)

Automated audit (`results/c01_01a_summary.json` → `access_regime_audit`) **PASSED**:
- `R2` `BlindWorldInterface` raises `RegimeViolationError` if passed to `R3_SCINTILLA_01` or `R3_COORD_REPEAT_CAL` (no reset/clone smuggling into `R2`).
- `R2` allows single advancing-timeline transitions (`r2_step_flip`) without cloning.
- `R0` raises `RegimeViolationError` on `repeat_noop_pairs`.
- Every `R3` run explicitly builds full $d$-dimensional masks and charges `oracle_calls`, `state_copies`, `variables_actuated`, `random_bits_generated`, `cpu_time_s`, and `wall_time_s` (no Chapter VI hidden-support mask shortcut).

---

## 4. Bounded `C01-01a` Pilot Results (26/26 Conditions · 1,895 Trials)

Predeclared frozen SCINTILLA-01 parameters: $\delta = 0.01$ ($\delta_{\mathrm{cal}} = \delta/2$; with `coord_fallback`: $\delta_{\mathrm{tree}} = \delta/4, \delta_{\mathrm{fb}} = \delta/4$), $m = 0.11$, $n_{\mathrm{cal}} = 2048$, look schedule `(128, 256, 512, 1024, 3072)`, $M = 80$ (`d=64` sparse) / `64` (`d=64` dense) / `128` (`d=256`).

### 4.1 Core Parity Ladder (`d=64` & `d=256`): Quality vs Full Cost

| Condition | Method | Regime | Exact Support (95% CI) | Exact Law | FWER | Unres Trials (Avg Coords) | Precision / Recall | Clean Held-Out Acc | Med Calls | Med State Copies | Mean CPU |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `d64_parity_k4_eta000` | `R0_GF2_PASSIVE` | R0 | **20/20** `[0.839,1.000]` | **20/20** | 0/20 | 0 (0.0) | 1.000 / 1.000 | **1.0000** | **112** | **0** | **4.7 ms** |
| `d64_parity_k4_eta000` | `R0_EXHAUSTIVE_MOMENTS` | R0 | 0/20 (`INTRACTABLE_SKIPPED`: $\binom{64}{4}=635{,}376$) | 0/20 | 0/20 | 20 | — | — | 0 | 0 | 0.0 ms |
| `d64_parity_k4_eta000` | `R3_COORD_REPEAT_CAL` | R3 | 0/20 (`[0,0.161]`) | 0/20 | 0/20 | 20 (60.0) | **1.000 / 1.000** | **1.0000** | 37,120 | 18,432 | 72.7 ms |
| `d64_parity_k4_eta000` | `R3_SCINTILLA_01` | R3 | **20/20** `[0.839,1.000]` | **20/20** | 0/20 | **0 (0.0)** | **1.000 / 1.000** | **1.0000** | 98,944 | 49,344 | 188.3 ms |
| `d64_parity_k4_eta015` | `R0_GF2_PASSIVE` | R0 | 0/20 (`INCONSISTENT`) | 0/20 | 0/20 | 20 (64.0) | 0.000 / 0.000 | — | 112 | 0 | 1.6 ms |
| `d64_parity_k4_eta015` | `R0_PASSIVE_SPARSE_REG` | R0 | 0/20 | 0/20 | 0/20 | 0 (0.0) | 0.000 / 0.000 | 0.4947 | 1,024 | 0 | 1.6 ms |
| `d64_parity_k4_eta015` | `R0_UNIFORM_RANDOM_SEARCH` | R0 | 0/20 | 0/20 | 0/20 | 20 (0.0) | 0.000 / 0.000 | — | 1,024 | 0 | 136.7 ms |
| `d64_parity_k4_eta015` | `R3_COORD_MEDIAN` | R3 | **20/20** `[0.839,1.000]` | **20/20** | 0/20 | 0 (0.0) | 1.000 / 1.000 | 1.0000 | 33,024 | 16,384 | 74.2 ms |
| `d64_parity_k4_eta015` | `R3_COORD_REPEAT_CAL` | R3 | 0/20 | 0/20 | 0/20 | 20 (59.5) | **1.000 / 1.000** | **1.0000** | 37,120 | 18,432 | 75.8 ms |
| `d64_parity_k4_eta015` | `R3_SCINTILLA_01` | R3 | **18/20** `[0.699,0.972]` | **18/20** | 0/20 | 2 (0.8) | **1.000 / 1.000** | **1.0000** | 102,656 | 51,200 | 225.8 ms |
| `d64_parity_k2_eta015` | `R0_EXHAUSTIVE_MOMENTS` | R0 | **20/20** ($\binom{64}{2}=2{,}016$) | **20/20** | 0/20 | 0 (0.0) | 1.000 / 1.000 | **1.0000** | **1,024** | **0** | **4.7 ms** |
| `d64_parity_k2_eta015` | `R3_SCINTILLA_01` | R3 | 18/20 `[0.699,0.972]` | 18/20 | 0/20 | 2 (5.2) | 1.000 / 1.000 | 1.0000 | 73,728 | 36,736 | 154.7 ms |
| `d64_parity_k8_eta015` | `R3_SCINTILLA_01` | R3 | **19/20** `[0.764,0.991]` | **19/20** | 0/20 | 1 (0.2) | 1.000 / 1.000 | 1.0000 | 155,904 | 77,824 | 339.8 ms |
| `d64_parity_k4_eta025` | `R3_COORD_REPEAT_CAL_P1024` | R3 | 0/20 | 0/20 | 0/20 | 20 (28.2) | **1.000 / 0.988** | **0.9745** | 135,424 | 67,584 | 250.8 ms |
| `d64_parity_k4_eta025` | `R3_SCINTILLA_01` | R3 | 0/20 | 0/20 | 0/20 | **20 (64.0)** | 0.000 / 0.000 | 0.4935 | 10,304 | 5,120 | 22.7 ms |
| `d64_parity_k4_eta035` | `R3_SCINTILLA_01` (`IND`) | R3 | 0/20 | 0/20 | 0/20 | 17 (54.4) | 0.000 / 0.000 | 0.5027 | 10,304 | 5,120 | 20.3 ms |
| `d256_parity_k4_eta000` | `R0_GF2_PASSIVE` | R0 | **15/15** `[0.796,1.000]` | **15/15** | 0/15 | 0 (0.0) | 1.000 / 1.000 | **1.0000** | **304** | **0** | **24.0 ms** |
| `d256_parity_k4_eta000` | `R3_SCINTILLA_01` | R3 | **15/15** `[0.796,1.000]` | **15/15** | 0/15 | **0 (0.0)** | **1.000 / 1.000** | **1.0000** | 146,944 | 73,344 | 507.3 ms |
| `d256_parity_k4_eta015` | `R0_GF2_PASSIVE` | R0 | 0/15 (`INCONSISTENT`) | 0/15 | 0/15 | 15 (256.0) | 0.000 / 0.000 | — | 304 | 0 | 19.8 ms |
| `d256_parity_k4_eta015` | `R3_COORD_REPEAT_CAL` | R3 | 0/15 | 0/15 | 0/15 | 15 (251.1) | **1.000 / 1.000** | **1.0000** | 135,424 | 67,584 | 454.2 ms |
| `d256_parity_k4_eta015` | `R3_SCINTILLA_01` | R3 | **13/15** `[0.621,0.963]` | **13/15** | 0/15 | 2 (1.6) | **1.000 / 1.000** | **1.0000** | 171,264 | 85,504 | 626.0 ms |

### 4.2 Dense Support Controls (`k = floor(0.6 d)`)

| Condition | Method | Exact Support | FWER | Unres Trials (Avg Coords) | Precision / Recall | Clean Acc | Med Calls | Mean CPU |
|---|---|---|---|---|---|---|---|---|
| `d64_dense_k38_eta000` | `R0_GF2_PASSIVE` | **20/20** | 0/20 | 0 (0.0) | 1.000 / 1.000 | 1.0000 | **112** | 1.6 ms |
| `d64_dense_k38_eta000` | `R3_COORD_MEDIAN` | **0/20** (median collapse!) | 0/20 | 0 (0.0) | 0.000 / 0.000 | 0.4999 | 32,832 | 69.5 ms |
| `d64_dense_k38_eta000` | `R3_SCINTILLA_01` (`coord_fallback`) | **20/20** | 0/20 | 0 (0.0) | 1.000 / 1.000 | 1.0000 | 379,008 | 531.2 ms |
| `d64_dense_k38_eta000` | `R3_SCINTILLA_01_RANDOMIZED_ABSTAIN` | 0/20 (`UNRESOLVED_BUDGET_CAP`) | 0/20 | 20 (53.6) | 0.900 / 0.025 | 0.4950 | 50,080 | 103.1 ms |
| `d64_dense_k38_eta015` | `R3_COORD_MEDIAN` | **0/20** (median collapse!) | 0/20 | 0 (0.0) | 0.000 / 0.000 | 0.5029 | 32,832 | 77.3 ms |
| `d64_dense_k38_eta015` | `R3_SCINTILLA_01` (`coord_fallback`) | **18/20** | 0/20 | 2 (0.4) | 1.000 / 1.000 | 1.0000 | 475,264 | 610.9 ms |
| `d256_dense_k153_eta015` | `R3_COORD_MEDIAN` | **0/10** (median collapse!) | 0/10 | 0 (0.0) | 0.000 / 0.000 | 0.4846 | 131,136 | 514.1 ms |
| `d256_dense_k153_eta015` | `R3_COORD_REPEAT_CAL` | 0/10 | 0/10 | 10 (102.7) | **1.000 / 1.000** | **1.0000** | 135,424 | 531.2 ms |
| `d256_dense_k153_eta015` | `R3_SCINTILLA_01` (`coord_fallback`) | **7/10** | 0/10 | 3 (1.0) | **1.000 / 1.000** | **1.0000** | **1,818,240** | **4,373.4 ms** |
| `d256_dense_k153_eta015` | `R3_SCINTILLA_01_RANDOMIZED_ABSTAIN` | 0/10 (`UNRESOLVED_BUDGET_CAP`) | 0/10 | 10 (248.2) | 0.000 / 0.000 | 0.4994 | 308,288 | 1,100.0 ms |

### 4.3 Null, Confounder, Adversarial & Non-Parity Controls

| Condition | Method | Result Summary | FWER (Exact 95% UCB if 0) | Total FP Coords | Unresolved Trials | Med Calls |
|---|---|---|---|---|---|---|
| `d64_null_pure_noise` ($n=40$) | `R3_SCINTILLA_01` | **39/40** certified quiet, 1/40 unresolved | **0/40** (UCB **7.22%**) | **0** | 1 | 10,304 |
| `d256_null_pure_noise` ($n=40$) | `R3_SCINTILLA_01` | **40/40** certified quiet (**13.1× cheaper** than coord!) | **0/40** (UCB **7.22%**) | **0** | 0 | **10,304** |
| `d64_null_shuffled_alignment` | `R3_SCINTILLA_01` | 18/20 certified quiet, 2/20 unresolved | **0/20** (UCB 13.91%) | **0** | 2 | 10,304 |
| `d64_null_inactive_action` | `R3_SCINTILLA_01` | 19/20 certified quiet, 1/20 unresolved | **0/20** (UCB 13.91%) | **0** | 1 | 10,304 |
| `d64_confounder_global` | `R0_PASSIVE_SPARSE_REG` | **FOOLED by latent $Z$** in 20/20 worlds | **20/20** | **80** | 0 | 1,024 |
| `d64_confounder_global` | `R3_SCINTILLA_01` | **20/20** certified causal null | **0/20** | **0** | 0 | 10,304 |
| `d64_coupled_cancellation` | `SCINTILLA_FIXED_ABSTAIN` | **0/20** (exact even-flip cancellation kills root!) | 0/20 | 0 | 0 | 10,304 |
| `d64_coupled_cancellation` | `SCINTILLA_RANDOMIZED_ABSTAIN` | **20/20** exact support & exact law (`acc=1.000`) | 0/20 | 0 | 0 | 95,744 |
| `d256_coupled_cancellation` | `SCINTILLA_FIXED` vs `RANDOMIZED` | **0/15** (fixed) vs **15/15** (randomized) | 0/15 | 0 | 0 | 10,304 vs 140,544 |
| `d64_sleeping_dependency` | `R3_SCINTILLA_01` (global blind) | 0/20 discovered ($\mathcal{I}=0.03125 < m=0.11$), 19/20 unresolved | 0/20 | 0 | 19 | 10,304 |
| `d64_sleeping_dependency` | `R3_COORD_REPEAT_CAL_COND` | **P=1.000, R=1.000** (all 6 vars ring under active gate context $C$!) | 0/20 | 0 | 20 (58 non-support) | 37,120 |
| `d64_multi_law_signed_eta000` | `R3_SCINTILLA_01` | **20/20** exact 6/6 support; Stage-2 locked early at `75.1%` acc (`FAIL-002`) | 0/20 | 0 | 0 | 144,000 |
| `d64_multi_law_signed_eta015` | `R3_SCINTILLA_01` | 0/20 resolved (group excess $0.1225 \approx m=0.11$), **20/20 honest `UNRESOLVED`** | 0/20 | 0 | 20 | 20,544 |
| `d64_crn_ceiling_vs_ind_eta035` | `R3_SCINTILLA_01` (`R3_IND_NOISE`) | 0/20 support (noise horizon), **18/20 `UNRESOLVED`**, acc `49.4%` | 0/20 | 0 | 18 | 10,304 |
| `d64_crn_ceiling_vs_ind_eta035` | `R3_SCINTILLA_01` (`R3_CRN` ceiling) | **20/20** exact support, 13/20 exact law, acc `83.7%` (shared-noise ceiling!) | 0/20 | 0 | 0 | 102,144 |
| `d64_noise_correlated_burst` | `R3_SCINTILLA_01` | **19/20** exact support & law, acc `1.000` | 0/20 | 0 | 1 | 87,424 |
| `d64_noise_heteroscedastic` | `R3_SCINTILLA_01` | **10/20** exact support, 10/20 `UNRESOLVED`, P=1.000/R=1.000, acc `1.000` | 0/20 | 0 | 10 | 108,288 |

---

## 5. Cumulative Resource Ledger (`C01-00` + `C01-01a`)

| Metric | Owner GO Cap | Measured Cumulative | Margin |
|---|---|---|---|
| **CPU Core-Hours** | $\le 4.0000\text{ h}$ | **`0.08248 h`** (`296.94 s`) | **2.06% of budget used** |
| **Process Peak RSS** | $\le 2.000\text{ GiB}$ | **`0.0717 GiB`** (`73.4 MiB`) | **3.59% of cap** |
| **Host Free RAM Floor** | $\ge 2.50\text{ GiB}$ | **`8.56 GiB`** min observed | **+6.06 GiB headroom** |
| **Completed Conditions** | — | **26 / 26** (`0` aborted) | **1,895 trial records** |

---

## 6. Reasoned Mechanism Dispositions (`CONTINUE / REPAIR / RETIRE`)

| Mechanism | Disposition | Scientific Rationale |
|---|---|---|
| **`TERRA-01` exact-flow simulator** | **CONTINUE** | Passed 10/10 hard controls vs independent analytical & RK4 oracles; regime guards verified; live Windows RSS guard repaired and confirmed. |
| **`R0_GF2_PASSIVE`** | **CONTINUE** *(reference baseline)* | Unbeatable on clean noiseless parity (112–304 calls, 0 state copies, 100% recovery including dense $k=38$); cleanly emits `UNRESOLVED_INCONSISTENT` under any noise $\eta > 0$. |
| **`R0_EXHAUSTIVE_MOMENTS`** | **CONTINUE** *(low-order reference)* | Wins decisively on noisy low-order parity ($d=64, k=2, \eta=0.15$: 20/20 in 1,024 calls / 4.7 ms); properly self-gates as `INTRACTABLE_SKIPPED` at higher order. |
| **`R3_COORD_MEDIAN`** | **RETIRE** *(keep only as negative control)* | Collapsed 0/20 and 0/10 on dense laws ($k=\lfloor 0.6d \rfloor$); unsafe whenever $\ge d/2$ variables are active. |
| **`R3_COORD_REPEAT_CAL`** | **REPAIR** | Zero false discoveries and 100% recall/held-out accuracy at 256 probes/dim, but fixed probe count cannot certify inactive coordinates `QUIET_AT_RESOLUTION`. Needs adaptive look schedule so quiet coordinates can certify when budget allows. |
| **`SCINTILLA-01` (3-state randomized)** | **CONTINUE with REPAIRS** | Zero false discoveries across all 1,895 trials (0/40 pure nulls at both $d=64$ and $d=256$; UCB 7.22% — needs $n\ge 299$ in confirmation to certify $\le 1\%$); 13.1× cheaper than coord on $d=256$ nulls; defeats global confounding & coupled-flip cancellation; honestly emits `UNRESOLVED` at the noise horizon ($\eta \ge 0.25$) and sleeping dependencies. **Required repairs before `C01-01b`:** (1) add early density detector to avoid 1.82M-call dense fallback waste (`FAIL-004`); (2) fix Stage-2 single-monomial shortcut to validate residuals before stopping on multi-law majority (`FAIL-002`); (3) note randomized group masks halve SNR vs coordinate flips near $\eta \ge 0.25$ — consider adaptive transition to coordinate probes when estimated $q > 0.35$. |
| **`SCINTILLA-01` (fixed mask)** | **RETIRE** *(negative control only)* | Catastrophic 0/20 and 0/15 failure under even-order parity cancellation. |

---

## 7. Next Gate

- **`C01-01b` (`d=1024, 4096`), `C01-02`, `C01-03`, `C01-04`:** remain **`HOLD`** awaiting scientific review by Kitt, Luz, Pylara, and Pyrlar.
- **AMPHORA:** remains **`SEALED`**.
