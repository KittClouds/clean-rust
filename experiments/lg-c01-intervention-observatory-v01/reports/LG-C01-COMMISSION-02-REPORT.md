# Operation Looking Glass · LG-C01 Commission 02 Engineering Report

- **Campaign:** `LG-C01` — The Intervention Observatory (`Commission 02`)
- **Engineering Station:** Maeris (CPU-only Python `3.13.15` + NumPy `2.5.3`, single-thread BLAS, zero new dependencies)
- **Disposition:** `proposed` evidence · **Qualification: `HOLD`** · **`C01-02`, `ARIADNE`, `C01-03`, `C01-04`: `HOLD`** · **`AMPHORA`: `SEALED`**
- **Immutable Archive Status:** `PENDING_IMMUTABLE_SOURCE` (`looking_glass_ch05.zip`, `looking_glass_ch06.zip` not yet on Windows host; `a001` frozen artifacts preserved untouched).

---

## 1. Track A — `C01-01a-R1` (`attempt a002`) & Hard Gate

All `a001` artifacts (`results/c01_00_receipt.json`, `results/c01_01a_*`, `results/failure_ledger.json`, `results/resource_ledger.json`) were preserved untouched. Repaired implementations live in `acquirers/learners_r1.py` and `eval/run_c01_01a_r1.py`.

### 1.1 Track A Hard Gate: **`PASS` (`11/11` checks, `26/26` conditions, `2,035` trials)**

| Repair Target | `a001` Baseline Defect | `a002` Repaired Outcome | Gate Status |
|---|---|---|---|
| **FAIL-003** (`noise_tag` grouping) | Merged `R3_IND_NOISE` & `R3_CRN` under `d64_crn_ceiling_vs_ind_eta035` | Keyed by `(condition_id, method, noise_tag)`: `R3_CRN` = **20/20** exact support vs `R3_IND_NOISE` = **0/20** (`UNRESOLVED`) | **PASS** |
| **FAIL-002** (LACUNA residual gate) | `y = sign(AB+CD+EF)` prematurely locked at **75.1%** clean acc | Independent repeat noise interval (`n_cal=4096`) + predeclared val looks `(1024, 3072, 8192)` + `q_U <= 0.08` + incompatibility guard (`2000/2000` tested) -> **20/20** (`1.0000` clean acc) | **PASS** |
| **FAIL-004** (Switching & nonempty masks) | `d256_dense_k153_eta015` cost **1,818,240** calls on tree-then-fallback | `original_fallback` (`685,312` calls) -> `cost_aware` (**`565,760`**) -> `shallow_tripwire` (**`508,416`**), all **10/10** exact (`1.0000` acc); `abstain` = `10/10 UNRESOLVED_BUDGET_CAP` (`248,192` calls). Nonempty small-group masks (`2 <= w <= 8`) improved calls on $k=2$ (`63,104` vs `70,016`) and $k=8$ (`155,904` vs `169,216`) at `20/20` | **PASS** |
| **FAIL-005** (Adaptive coord quiet cert.) | Fixed 256 probes/dim certified **0/20** & **0/15** exact support | Adaptive multi-look `(128..4096)` certified **20/20** (`d64, eta=0`), **20/20** (`d64, eta=0.15`), **14/15** (`d256, eta=0.15` at max 3072) -> **15/15** at max 4096 | **PASS** |
| **Nulls & Confounders** | — | **0** accepted pure-noise laws (`0/40` $d=64$, `0/40` $d=256$); **0** FP causal coords across pure noise, shuffled alignment, inactive action, and global confounder | **PASS** |
| **Sleeping Dependency** | Blind global missed $\mathcal{I}=0.03125 < m=0.11$ | Blind `SCINTILLA-01-R1`: **0/20** support (LACUNA accepted `+1` at `98.28%` global acc $\le 0.08$ error); targeted context `R3_COORD_ADAPTIVE_R1_COND_CONTEXT`: **20/20** exact 6/6 support | **PASS** |

*Note on `a002` gate iterations:* Two intermediate `a002` runs (`HOLD_FAILED`, `8/10` then `8/10`) caught level-2 (`width=d/4`) premature sparse tripwire firing, `val_looks=(512, 1536)` Hoeffding rectangle width exceeding `q_target=0.08` at $\eta=0.15$, and a single borderline coordinate at `d=256` needing the `4096` look tail. Logged in `results/r1_failure_ledger.json`.

---

## 2. Track B1 — `C01-01b` Scaling (`attempt a003`, `d = 1024, 4096`)

### 2.1 Empirical Crossover (`k = 4`, $\eta = 0.15$, `R3_IND_NOISE` — No Extrapolation)

| Dim $d$ | `R3_COORD_ADAPTIVE_R1` Med Calls (CPU) | `SCINTILLA-01-R1` Med Calls (CPU) | Call Ratio (Coord / Scintilla) | CPU Speedup | Exact Support (Coord / Scintilla) |
|---|---|---|---|---|---|
| **64** | 167,424 (`364.8 ms`) | **94,464** (`207.0 ms`) | **1.77×** | **1.76×** | `20/20` / `20/20` |
| **256** | 852,480 (`1,937.5 ms`) | **157,184** (`628.1 ms`) | **5.42×** | **3.09×** | `15/15` / `15/15` |
| **1,024** | 3,367,424 (`25,121.9 ms`) | **200,704** (`1,560.9 ms`) | **16.78×** | **16.09×** | `5/5` / `10/10` |
| **4,096** | 13,608,192 (`355,335.9 ms`) | **253,440** (`35,090.6 ms`) | **53.69×** | **10.13×** | `2/2` / `5/5` |

- **Matched-Access `R0` References:** On noiseless $k=4$ parity, `R0_GF2_PASSIVE` solved **10/10** at $d=1024$ (**1,072** calls, `367 ms`) and **5/5** at $d=4096$ (**4,144** calls, `11.4 s`); at $\eta = 0.15$ it honestly emitted `UNRESOLVED_INCONSISTENT` (**0/10**, **0/5**). Passive sparse regression (`R0_PASSIVE_SPARSE_REG`) and uniform random search (`R0_UNIFORM_RANDOM_SEARCH`) got **0/10** at $d=1024, \eta=0.15$.
- **300-Trial Pure-Noise Confirmation (`d1024_null_pure_noise_300confirm`):** Frozen `R3_SCINTILLA_R1_COST_AWARE` produced **`0/300` false-discovery worlds**, **`0/300` accepted pure-noise laws**, **`0` false-positive coordinates**, median **`23,040` calls / `220.5 ms`**, yielding an exact one-sided 95% upper failure-rate bound of **`0.00994` (`< 1.00%`)** on this tested population.
- **Dense & Higher-$k$ Scaling Findings (`B1` Limitation Disclosed):**
  - On `d1024_dense_k614_eta015`, `SCINTILLA-01-R1` recovered `3/3` (`100%` acc) in `2,165,248` calls vs `COORD` `1,347,584` calls (while `abstain` honestly returned `3/3 UNRESOLVED_BUDGET_CAP` in `413,952` calls).
  - On `d1024_parity_k8_eta015` (`8/10` exact, `1.73M` calls) and `d4096_parity_k16_eta015` (`3/5` exact, `18.69M` calls, `448 s/trial`), **level-3 (8-bin) occupancy mistook sparse $k=8, 16$ for dense laws** (`8/8` bins occupied!), falsely tripping coordinate fallback on `d=4096` and pushing Commission 02 CPU past its `1.50 h` soft target. **Repair needed before further $k\ge 8$ scaling:** check occupancy decay across depth $\ge \log_2(k_{\max})+2$ instead of fixed level 3.

---

## 3. Track B2 — `NOCTILUCA` (`attempt a004`, Explicit `R3`)

Results across `results/b2_noctiluca_summary.json`:

| Scenario ($d=64$, explicit `R3`) | Policy | Exact Support | FWER (FP) | Unresolved | Sticky Detected (`q_imm` -> `q_lag`) | Med Calls |
|---|---|---|---|---|---|---|
| `b2_rare_context_blind` ($\eta=0.10$) | `fixed_guarded` / `adaptive_guarded` | `0/20` / `0/20` | `0/20` (`0`) | `4` / `0` | `0` (`0.18` -> `0.18`) | `13,824` |
| `b2_rare_context_targeted` ($\eta=0.10$) | `fixed_guarded` | `1/20` | `0/20` (`0`) | `19` | `0` (`0.182` -> `0.174`) | `15,104` |
| `b2_rare_context_targeted` ($\eta=0.10$) | **`adaptive_guarded`** | **`18/20`** | `0/20` (`0`) | `2` | `0` (`0.181` -> `0.180`) | `16,192` |
| `b2_sparse_parity_eta022` | `fixed_guarded` vs **`adaptive_guarded`** | `0/20` vs **`15/20`** | `0/20` (`0`) | `20` vs `5` | `0` (`0.334` -> `0.356`) | `14.8k` vs `16.1k` |
| `b2_sticky_null_rho050` ($\eta=0.15$) | `adaptive_guarded` vs `fixed_unguarded` | `20/20` / `20/20` | `0/20` (`0`) | `0` | **`17/20`** vs `0/20` (`0.123` -> `0.265`) | `13,824` |
| `b2_sticky_null_rho080` ($\eta=0.15$) | `adaptive_guarded` vs `fixed_unguarded` | `20/20` / `20/20` | `0/20` (`0`) | `0` | **`20/20`** vs `0/20` (`0.052` -> `0.253`) | `13,824` |
| `b2_pure_noise_null` ($n=40$) | `fixed_guarded` / `adaptive_guarded` | `29/40` / `27/40` | **`0/40`** (`0`) | `11` / `13` | `0` (`0.50` -> `0.50`) | `13,824` |

Adaptive confirmation decisively outperformed fixed-budget confirmation on weak/rare signals (`18/20` vs `1/20` targeted rare context; `15/20` vs `0/20` at $\eta=0.22$) with zero false discoveries, and lagged repeat calibration detected the `4.8×` sticky-noise deflation (`0.052` vs `0.253`) in `20/20` trials at $\rho=0.80$.

---

## 4. Track B3 — Temporal Law Triage (`attempt a005`)

Results in `results/b3_triage_summary.json` (strictly separating immutable `LawIdentity` records from temporal `ActivationEpoch` logs):

- **B3.1 Residual Gate + Incompatibility Guard (`2,000` trials/cell, $n_c=n_v=8192$, $\delta=0.01$):**
  - At $\eta=0.15, q=0.0156$: strict clean-risk gate (`q_U <= 0.08`) accepts `1999/2000`; at $q=0.08$, naive still accepts `1499/2000` while strict rejects/holds `2000/2000`.
  - At $\eta=0.35, q=0.0$: strict accepts `23/2000` (honestly retaining `1977/2000` `UNRESOLVED`) while naive accepts `1433/2000` even at $q=0.25$!
  - **Incompatibility injection (`cal_eta=0.25`, `val_err=0.0`):** `2000/2000` detected as `UNRESOLVED_MODEL_OR_INSTRUMENT_INCOMPATIBLE`.
- **B3.2 Triage Across 8 Scenarios (`200` trials each, 64-state panel, $\eta=0.15$):**
  - `1_stable_iid`: `RETAIN` **199/200** (`REFINE` 1)
  - `2_localized_contextual_failure`: `REFINE_CANDIDATE` **200/200**
  - `3_novel_global_drift`: `SUSPEND_CANDIDATE` **200/200**
  - `4_returning_archived_regime`: `SWITCH_CANDIDATE_VALIDATED` **195/200** with fresh `n=128` multiplicity validation (`UNRESOLVED_REACTIVATION_INSUFFICIENT`: 4, `SUSPEND`: 1); immutable `LAW_INV_X0` preserved and new `ActivationEpoch` appended.
  - `5a_sensor_inversion_primary_only`: `INSTRUMENT_OR_WORLD_UNRESOLVED_SENSOR_AMBIG` **199/200** (refusing to guess!).
  - `5b_sensor_inversion_with_redundant`: `SENSOR_FAULT_PRIMARY_INVERSION` **200/200** (`200` redundant discrepancy flags).
  - `6_correlated_noise_burst` ($\rho=0.8$): `INSTRUMENT_OR_WORLD_UNRESOLVED_CORR_NOISE` **117/200** (`RETAIN` 82, `REFINE` 1).
  - `7_restricted_panel_hides_rare_gate` (62/64 states): `UNRESOLVED_INDISTINGUISHABLE_PANEL` **199/200** (refusing to claim `RETAIN`!).
- **B3.3 Absent Archived Laws & Archive Multiplicity (`2,000` trials/cell):**
  - Naive exact agreement suffered `115/2000` ($M=16, n=8$), `1284/2000` ($M=256, n=8$), `1970/2000` ($M=1024, n=8$), and `29/2000` ($M=1024, n=16$) false archive matches; fresh `n=64` confirmation with $\delta/M$ Hoeffding separation margin reduced false archive reactivations to **`0/2000` across all 9 cells**.

---

## 5. Full Resource Ledger & Dispositions

| Segment | CPU Time | CPU Core-Hours | Peak Process RSS | Min Host Free RAM | Notes |
|---|---|---|---|---|---|
| `a001` (`C01-00` + `C01-01a`) | `296.94 s` | `0.08248 h` | `0.0717 GiB` | `8.56 GiB` | Preserved frozen |
| `a002` (Track A `C01-01a-R1`) | `554.28 s` | `0.15397 h` | `0.0742 GiB` | `7.75 GiB` | Plus 2 logged intermediate gate iterations |
| `a003` (Track B1 prep + `C01-01b`) | `5,667.83 s` | `1.57440 h` | `0.0827 GiB` | `6.75 GiB` | Includes `500s` cancelled `task-160`, `428s` bench `task-172`, and `[8/8]` `d4096 k=16` (`2294s`) |
| `a004` (Track B2 `NOCTILUCA`) | `27.20 s` | `0.00756 h` | `0.035 GiB` | `8.8 GiB` | Explicit `R3` |
| `a005` (Track B3 `Temporal Triage`) | `2.56 s` | `0.00071 h` | `0.037 GiB` | `8.82 GiB` | Micro-probes + registry |
| **Commission 02 Total** | **`6,251.87 s`** | **`1.73663 h`** | **`0.0827 GiB`** | **`6.75 GiB`** | **Exceeded `1.50 h` soft target by `+0.237 h` due to `k=16 d=4096` tripwire misfire** |
| **Campaign Cumulative Total** | **`6,548.81 s`** | **`1.81911 h`** | **`0.0827 GiB`** | **`6.75 GiB`** | **45.5% of `4.000 h` absolute campaign cap** |

### Mechanism Dispositions
- **CONTINUE:** `LACUNA` residual gate + incompatibility guard, `R3_COORD_ADAPTIVE_R1`, `NOCTILUCA` adaptive + lagged sticky-noise detector, Temporal Law Triage (`LawIdentity`/`ActivationEpoch` separation + multiplicity reactivation + redundant sensor check).
- **CONTINUE WITH REPAIR:** `SCINTILLA-01-R1` — replace fixed level-3 occupancy tripwire with depth-decaying occupancy ($\ge \log_2 k_{\max} + 2$) so sparse $k \in \{8, 16\}$ at $d \ge 1024$ does not trigger $d$-coordinate fallback (`FAIL-006`).
- **RETIRE (negative controls only):** `R3_COORD_MEDIAN`, fixed-mask `SCINTILLA`, naive non-multiplicity archive matching, naive residual gate without noise inversion.
