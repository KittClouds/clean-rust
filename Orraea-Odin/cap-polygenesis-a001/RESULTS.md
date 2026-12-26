# CAP-POLYGENESIS-a001 · Principal 600-Second Reference Reactor Results

**Campaign:** `cap-polygenesis-a001`  
**Binary:** `C:\orraea-odin-target\cap-polygenesis-a001\cap_polygenesis_a001.exe` (`660,992 B`, SHA-256 `ed2355fee70da2a125a6f729cfed7992248d6bb5e3624edf27c518bc5a1b1511`)  
**Principal Wall-Clock:** `606,766 ms` (`606.8 s`, 8 native workers)  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

---

## 1. Mandatory Causal Preflight & Python Oracle Summary

| Verification Suite | Outcome | Key Evidence |
|---|---|---|
| 15-Gate Native Causal Preflight | **15 / 15 PASS** | `G01`–`G15` all PASS ([PREFLIGHT-RECEIPT.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/PREFLIGHT-RECEIPT.json)) |
| Independent Native == Python World Parity | **6 / 6 BIT-EXACT** | Identical `c_p0`, `is_test`, `obs_order_0`, and 64-bit `world_digest` across all 6 shared fixtures |
| Static Hygiene | **PASS** | `0` floats, `0` `do`, `0` scenario-ID leaks in `poly_kernels.odin` |
| Frozen Donor Custody | **129 / 129 PASS** | `0` modified, `0` missing, `0` added across 10 donor roots |
| Live Donor Consumption | **PASS** | `43,257,677` `credit/src` calls, `8/8` `cbwa-v2` continuations, live `cap-frozen` S1–S6 parity |

---

## 2. Five-Phase 600-Second Reactor Accounting

Source: [RUNTIME-ACCOUNTING.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/RUNTIME-ACCOUNTING.json)

| Phase | Description | Elapsed (ms) | Trials | Observations | Conservation Drifts |
|---|---|---:|---:|---:|---:|
| Phase I | Calibration & live `cap-frozen` baseline parity | 61,299 | 6,542 | 11,129,828 | **0** |
| Phase II | Massive discovery populations (64 configs × 27 habitats) | 180,699 | 15,670 | 26,049,933 | **0** |
| Phase III | Coalition & evolutionary refinement (+50 mutants = 114 configs) | 180,970 | 14,270 | 23,019,959 | **0** |
| Phase IV | Structural plasticity, live CbWA (8/8) & susceptibility stress | 120,930 | 8,245 | 14,441,798 | **0** |
| Phase V | Frozen-candidate blind holdout (`900e9..949e9`) & paired ablations | 60,453 | 5,949 | 10,437,931 | **0** |
| **Total** | **All 5 Phases** | **606,766** | **50,676** | **85,079,449** | **0** |

- **Total candidate evaluations:** `103,782,981`
- **Total atomic conservation transactions:** `156,606` (**`0` drifts**)
- **Phase IV CbWA continuation parity:** **`8 / 8 PASS`** (`2,256 B` serialized crystal)
- **Phase IV Susceptibility stress:** `isolated_l1_sum = 0`, `coherent_l1_sum = 4,608`
- **Live `cap-frozen` S1–S6 baseline reference (`root = b00221540fc0e135`):** `S1_un = 0`, `S2_births = 0`, `S3_un = 1,760` (`1.756` MAE), `S5_p2 = 272`, `S6_p3 = 140`.

---

## 3. Frozen Dev Roster & Blind Holdout Generalization (`900e9..949e9`)

All 8 candidates were selected strictly on DEV Phases I–III (`100e9..399e9`) using equal-habitat-weighted Macro MAE and frozen (`digest = 51d7f67c4fe3f999`) prior to blind Phase V evaluation ([FROZEN-CANDIDATES.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/FROZEN-CANDIDATES.json)):

| Idx | Role | Label | Objective | Dev Trials | Dev MAE | Holdout Trials | Holdout MAE | Holdout Exact | Holdout False Births |
|---:|---|---|---|---:|---:|---:|---:|---:|---:|
| 0 | Generalist (Zero FB) | `P3_Hillclimb_42` | `Clipped_Huber` | 8,528 | 1.015 | 429 | **1.038** | 79 | **0** |
| 1 | Specialist S3 | `P2_Explore_34` | `Adaptive_Causal` | 242 | 1.372 | 428 | 1.413 | 60 | **0** |
| 2 | Specialist H19 | `P2_Explore_17` | `Clipped_Huber` | 245 | 0.977 | 428 | **1.033** | 68 | **0** |
| 3 | Specialist H18 | `P2_Explore_20` | `L1` | 245 | 1.186 | 427 | 1.180 | 78 | **0** |
| 4 | Specialist H15 | `P3_Hillclimb_46` | `L2` | 283 | 1.140 | 427 | 1.048 | 72 | **0** |
| 5 | Specialist H12 | `P3_Hillclimb_11` | `L1` | 289 | 1.295 | 425 | 1.178 | 75 | **0** |
| 6 | Specialist S6 | `P2_Explore_05` | `L2` | 247 | 0.982 | 425 | 1.046 | 72 | **0** |
| 7 | Unrestricted Lowest MAE | `P2_Explore_46` | `Trimmed_L2` | 242 | 1.028 | 424 | **1.019** | 72 | **0** |

**Key observation:** Tight DEV-to-Holdout tracking across all 8 frozen models (e.g., `P3_Hillclimb_42`: `1.015 -> 1.038`; `P2_Explore_46`: `1.028 -> 1.019`), and **`0` false noise births across all `3,413` blind holdout trials**.

---

## 4. Matched Paired Causal Ablations (Phase V Blind Holdout)

Every pair executes on the exact same immutable world fixture and pre-shuffled observation stream ([PAIRED-ABLATIONS.csv](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/PAIRED-ABLATIONS.csv)):

| Comparison (`Champion idx=0` vs Comparator) | Pairs | Wins / Ties / Losses | Champ MAE | Comparator MAE | Error Ratio | False Births (Ch / Cmp) |
|---|---:|---:|---:|---:|---:|---:|
| vs `Direct_Sparse` | 423 | **369 / 39 / 15** | **1.028** | 6.096 | **5.93× better** | 0 / 0 |
| vs `Joint_LR_Sparse` | 423 | **411 / 0 / 12** | **1.028** | 6.088 | **5.92× better** | 0 / 0 |
| vs `Coop_No_Lifecycle` | 422 | **202 / 126 / 94** | **1.026** | 1.231 | **1.20× better** | 0 / 0 |
| vs `Lifecycle_No_Coop` | 422 | **165 / 138 / 119** | **1.026** | 1.163 | **1.13× better** | 0 / 0 |
| vs `Greedy_Single` | 423 | **169 / 136 / 118** | **1.028** | 1.162 | **1.13× better** | 0 / 0 |
| vs `Multistart_Greedy` | 423 | **164 / 139 / 120** | **1.028** | 1.161 | **1.13× better** | 0 / 0 |

---

## 5. Complete 27-Habitat Blind Holdout Matrix (`Champion idx=0` vs Arms)

Source: [HOLDOUT-RESULTS.csv](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/HOLDOUT-RESULTS.csv) & [PAIRED-ABLATIONS.csv](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/PAIRED-ABLATIONS.csv)

| Habitat | Direct | Joint LR | Greedy | Coop-NoLife | Life-NoCoop | **Champ0** | Exact / Tr | False Births |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `H00_S1_Shared_Law_Exc` | 3.970 | 3.957 | 0.551 | 0.571 | **0.547** | 0.859 | 0 / 16 | 0 |
| `H01_S2_Pure_Noise_Refuse` | 2.171 | 3.522 | 2.171 | 2.171 | 2.171 | 2.188 | 0 / 16 | **0** |
| `H02_S3_Overlapping_Rank3` | 2.351 | 3.465 | 1.622 | 1.391 | 1.523 | **1.388** | 0 / 15 | 0 |
| `H03_S4_Migrating_Exc` | 3.993 | 5.567 | **0.504** | 0.573 | 0.545 | 0.789 | 0 / 16 | 0 |
| `H04_S5_Factor_Change_Rev` | 4.039 | 6.528 | 0.609 | 0.904 | 0.522 | **0.221** | 6 / 16 | 0 |
| `H05_S6_Recurring_Wake` | 4.069 | 7.217 | 0.930 | 2.111 | 1.075 | **0.790** | 6 / 17 | 0 |
| `H06_N32_Rank4_Mixed` | 6.102 | 6.161 | 1.972 | 2.129 | 2.178 | **1.820** | 0 / 17 | 0 |
| `H07_N64_Rank6_Local_Glob` | 8.111 | 7.343 | **0.444** | 1.201 | 0.527 | 1.119 | 0 / 16 | 0 |
| `H08_N128_Rank4_Sparse25` | 6.128 | 6.169 | 0.913 | 0.931 | 0.921 | **0.746** | 0 / 16 | 0 |
| `H09_Low_Obs_10pct` | 4.991 | 5.770 | 4.601 | 4.601 | 4.601 | **3.914** | 0 / 15 | 0 |
| `H10_High_Obs_90pct` | 4.961 | 4.666 | 0.114 | 0.137 | 0.137 | **0.092** | 7 / 15 | 0 |
| `H11_Clustered_Corrupt` | 3.935 | 4.216 | 1.042 | 1.874 | 1.147 | **0.616** | 0 / 15 | 0 |
| `H12_Adversarial_Corrupt` | 3.972 | 4.671 | **1.364** | 1.665 | 1.460 | 1.463 | 0 / 15 | 0 |
| `H13_Gradual_Drift` | 3.913 | 6.815 | 0.853 | 0.907 | **0.662** | 0.797 | 5 / 15 | 0 |
| `H14_Irregular_Scales` | 37.584 | 17.051 | 9.142 | 8.559 | 9.849 | **8.030** | 0 / 15 | 0 |
| `H15_Noncontig_Support` | 2.235 | 3.625 | 0.926 | **0.524** | 0.933 | 0.679 | 0 / 16 | 0 |
| `H16_Equal_Strength_Comp` | 2.927 | 4.054 | **0.075** | 0.439 | **0.075** | 0.462 | 5 / 16 | 0 |
| `H17_Strongly_Correlated` | 4.604 | 4.537 | 1.169 | 1.225 | 1.114 | **0.973** | 0 / 16 | 0 |
| `H18_Weak_Local_Under_Dom` | 11.990 | 5.444 | **0.010** | **0.010** | **0.010** | **0.010** | 15 / 16 | 0 |
| `H19_Opposing_Cancel_Coop` | 4.149 | 5.304 | **0.000** | 0.612 | **0.000** | 0.612 | 8 / 16 | 0 |
| `H20_Multi_Valid_Ambig` | 4.000 | 3.602 | **0.055** | **0.055** | **0.055** | **0.055** | 14 / 17 | 0 |
| `H21_Missing_Rows_Cols` | 4.052 | 4.541 | 3.076 | 3.141 | 3.039 | **2.904** | 0 / 17 | 0 |
| `H22_Nonrandom_Mask` | 3.977 | 4.287 | 0.790 | 1.593 | 1.208 | **0.227** | 11 / 17 | 0 |
| `H23_Structured_Noise` | 1.837 | 3.152 | 1.837 | 1.837 | 1.837 | **1.837** | 0 / 17 | **0** |
| `H24_Over_Capacity_Slots` | 4.536 | 5.708 | 3.472 | 2.990 | **2.626** | 3.043 | 0 / 16 | 0 |
| `H25_Extended_Absence_Rec` | 4.958 | 8.541 | 0.910 | 3.809 | **0.567** | 1.204 | 1 / 15 | 0 |
| `H26_Unidentifiable_Equiv` | **0.000** | 3.483 | 3.716 | 3.450 | 3.450 | 3.733 | 1 / 15 | 0 |

---

## 6. Honest 10-Category Memory Accounting

Source: [MEMORY-ACCOUNTING.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-polygenesis-a001/MEMORY-ACCOUNTING.json) (Logical payload explicitly separated from static allocated capacity and transient workspace):

| Habitat ($N$) | Logical Payload (B) | Sheltered (B) | Residual $E$ (B) | $\Omega$ Mask (B) | Resident Structs (B) | Serialized CbWA (B) | Cand Pools (B) | Workspace (B) | Alloc Capacity (B) | Peak Working (B) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `H00_S1` ($16$) | 290 | 0 | 234 | 32 | 662 | 2,490 | 10,968 | 442,976 | 233,464 | 676,440 |
| `H06` ($32$) | 3,792 | 20 | 3,624 | 128 | 6,528 | 6,136 | 10,968 | 442,976 | 233,464 | 676,440 |
| `H07` ($64$) | 8,504 | 0 | 7,848 | 512 | 14,072 | 10,872 | 10,968 | 442,976 | 233,464 | 676,440 |
| `H08` ($128$) | 6,706 | 0 | 4,386 | 2,048 | 9,838 | 8,434 | 10,968 | 442,976 | 233,464 | 676,440 |
