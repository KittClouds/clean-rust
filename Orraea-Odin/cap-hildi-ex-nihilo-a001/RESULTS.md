# CAP-HILDI-EX-NIHILO-a001 · Principal 600-Second Open Evolutionary Results

**Campaign:** `cap-hildi-ex-nihilo-a001`  
**Binary:** `C:\orraea-odin-target\cap-hildi-ex-nihilo-a001\cap_ex_nihilo_a001.exe` (`605,184 B`, SHA-256 `46164af9a65be9d5f7d8441ed0624290ecd7a2844f6a53d915fe4dff5d85d775`)  
**Principal Wall-Clock:** `600,112 ms` (`600.1 s`, 8 native workers)  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

---

## 1. Preflight & Independent Python Oracle Summary

| Verification Suite | Outcome | Evidence |
|---|---|---|
| 10-Gate Native Preflight | **10 / 10 PASS** | `E01`–`E10` all PASS; exact `0` error on `EX1` (`0 vs 108`), `EX2` (`0 vs 1261`), `EX6` (`0 vs 114`); `21 vs 160` on `EX3`; `0/8` false births on `S2`, `H23`, `EX8` |
| Native == Python World Parity | **6 / 6 BIT-EXACT** | Identical `c_p0`, `is_test`, `obs_order_0`, and 64-bit `world_digest` ([ORACLE-VERIFY.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-hildi-ex-nihilo-a001/ORACLE-VERIFY.json)) |
| Static Hygiene | **PASS** | `0` floats, `0` `do`, `0` habitat-ID leaks in `ex_grammars.odin` |
| Frozen Donor Custody | **129 / 129 PASS** | `0` modified, `0` missing, `0` added across 10 donor roots |
| Live Donors | **PASS** | `85,961,102` `credit/src` calls, `8/8` `cbwa-v2` continuations (`3,432 B`), live `cap-frozen` S1 parity |

---

## 2. Four-Phase 600-Second Evolutionary Reactor Accounting

Source: [RUNTIME-ACCOUNTING.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-hildi-ex-nihilo-a001/RUNTIME-ACCOUNTING.json)

| Phase | Description | Elapsed (ms) | Trials | Observations | Drifts |
|---|---|---:|---:|---:|---:|
| Phase I | Initial 6-grammar ecology (48 genomes × 18 habitats) | 120,022 | 186,216 | 216,991,890 | **0** |
| Phase II | Generational genome evolution (+62 children = 110 genomes) | 210,017 | 334,142 | 389,579,859 | **0** |
| Phase III | Counterexample stress & live `cbwa-v2` continuations (`8/8`) | 150,007 | 280,100 | 326,787,718 | **0** |
| Phase IV | Frozen 8-genome blind holdout (`950e9..999e9`) & paired head-to-head | 120,020 | 219,442 | 256,046,052 | **0** |
| **Total** | **All 4 Phases** | **600,112** | **1,019,900** | **1,189,405,519** | **0** |

- **Total candidate evaluations:** `143,616,397`
- **Total atomic conservation transactions:** `2,687,415` (**`0` conservation drifts!**)

---

## 3. Frozen Evolved Genomes (`digest = 24f430eaebe24d13`, Blind Holdout `950e9..999e9`)

Source: [FROZEN-GENOMES.json](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-hildi-ex-nihilo-a001/FROZEN-GENOMES.json)

| Idx | Role | Label | Gen | Evolved Grammar Bonuses `[G0..G5]` | Dev Macro MAE | Holdout Trials | Holdout MAE | Holdout Exact | Holdout FB |
|---:|---|---|---:|---|---:|---:|---:|---:|---:|
| 0 | Evolved Champion (Zero FB) | `Gen2_Evolved_42` | 1 | `[+12, 0, 0, 0, 0, 0]` | 0.589 | 18,292 | **0.366** | 7,587 | **0** |
| 1 | Specialist G1 Additive | `Gen2_Evolved_32` | 2 | `[-16, +24, 0, -8, -36, -30]` | 0.625 | 18,291 | 0.382 | 7,435 | **0** |
| 2 | Specialist G2 Walsh | `ExNihilo_All6_Default` | 0 | `[0, 0, 0, 0, 0, 0]` | 0.610 | 18,291 | 0.374 | 7,421 | **0** |
| 3 | Specialist G3 Shift | `Gen2_Evolved_35` | 2 | `[+16, +30, -8, +36, +14, 0]` | 0.608 | 18,289 | 0.372 | 7,271 | **0** |
| 4 | Specialist G5 ModGate | `Gen2_Evolved_55` | 2 | `[0, 0, -8, 0, 0, -12]` | 0.600 | 18,287 | 0.374 | 7,420 | **0** |
| 5 | Specialist Mixed Ecology | `Gen2_Evolved_07` | 2 | `[+16, 0, -8, +10, -12, -12]` | 0.596 | 18,286 | **0.365** | **7,608** | **0** |
| 6 | Specialist CAP S3 | `Gen1_Ecology_14` | 1 | `[+16, -24, -8, +24, +8, 0]` | 0.606 | 18,285 | 0.372 | 7,274 | **0** |
| 7 | Unrestricted Lowest MAE | `Gen1_Ecology_18` | 1 | `[+24, -24, -8, -8, -24, -24]` | 0.592 | 18,285 | 0.366 | 7,480 | **0** |

**Zero false noise births (`0 / 146,308` blind holdout trials!) across ALL 8 frozen evolved genomes.**

---

## 4. Matched Blind Holdout Head-to-Head (`18,284` Pairs per Comparator)

Source: [PAIRED-VS-RANK1.csv](file:///C:/code%20land/clean-rust/Orraea-Odin/cap-hildi-ex-nihilo-a001/PAIRED-VS-RANK1.csv)

| Evolved Champion vs Comparator | Habitat Group | Pairs | Wins / Ties / Losses | Ex Macro MAE | Cmp Macro MAE | Exact (Ex / Cmp) | Ex FB |
|---|---|---:|---:|---:|---:|---:|---:|
| vs **`Rank1_Only_CAP_G0`** | **ALL 18 Habitats** | 18,284 | **8,676 / 9,371 / 237** | **0.600** | 1.331 | **7,586 / 2,281** | **0** |
| vs **`Rank1_Only_CAP_G0`** | **Beyond-CAP (8)** | 8,120 | **6,480 / 1,630 / 10** | **0.484** | 1.930 | **5,015 / 425** | **0** |
| vs **`Rank1_Only_CAP_G0`** | **Common CAP (10)** | 10,164 | **2,196 / 7,741 / 227** | **0.693** | 0.851 | **2,571 / 1,856** | **0** |
| vs `Direct_Sparse` | ALL 18 Habitats | 18,284 | **14,937 / 3,341 / 6** | **0.600** | 3.707 | **7,586 / 0** | **0** |
| vs `Abl_No_Walsh_Shift` | ALL 18 Habitats | 18,284 | **4,551 / 13,541 / 192** | **0.600** | 0.991 | **7,586 / 4,960** | **0** |
| vs `Abl_No_Coupled_Mod` | ALL 18 Habitats | 18,284 | **3,712 / 14,321 / 251** | **0.600** | 0.796 | **7,586 / 5,437** | **0** |

---

## 5. Complete 18-Habitat Blind Holdout Breakdown (`Ex-Nihilo Champion` vs `Rank1-Only CAP` vs `Direct Sparse`)

| Habitat | Beyond CAP? | Direct MAE | Rank1-Only MAE | **Ex-Nihilo MAE** | W / T / L vs Rank1 | Logical Bytes (Ex / R1) | Exact (Ex / R1) | FB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `E00_S1_Shared_Law_Exc` | No | 3.999 | 0.212 | **0.211** | 7 / 1008 / 1 | 235 / 238 | 114 / 115 | 0 |
| `E01_S2_Pure_Noise_Refuse` | No | 2.220 | 2.220 | **2.220** | 0 / 1016 / 0 | 1,056 / 1,056 | 0 / 0 | **0** |
| `E02_S3_Overlapping_Rank3` | No | 2.240 | 1.545 | **1.489** | 126 / 876 / 15 | 782 / 833 | 4 / 4 | 0 |
| `E03_S4_Migrating_Exc` | No | 4.006 | 0.195 | **0.193** | 13 / 994 / 10 | 233 / 234 | 134 / 132 | 0 |
| `E04_S5_Factor_Change_Rev` | No | 3.993 | 0.566 | **0.419** | 289 / 621 / 107 | 222 / 294 | 528 / 423 | 0 |
| `E05_S6_Recurring_Wake` | No | 4.020 | 0.273 | **0.208** | 127 / 801 / 90 | 138 / 169 | 781 / 793 | 0 |
| `E06_H15_Noncontig_Support` | No | 2.246 | 1.084 | **0.230** | **1016 / 0 / 0** | 1,236 / 1,406 | 9 / 0 | 0 |
| `E07_H18_Weak_Local` | No | 11.999 | 0.124 | **0.124** | 0 / 1016 / 0 | 435 / 435 | 0 / 0 | 0 |
| `E08_H19_Opposing_Cancel` | No | 3.995 | 0.470 | **0.019** | **618 / 394 / 4** | **39 / 92** | **1001 / 389** | 0 |
| `E09_H23_Structured_Noise` | No | 1.819 | 1.819 | **1.819** | 0 / 1015 / 0 | 1,020 / 1,020 | 0 / 0 | **0** |
| **`E10_EX1_Additive_Potential`** | **Yes** | 4.316 | 3.052 | **0.218** | **1014 / 1 / 0** | **211 / 1,047** | **706 / 0** | 0 |
| **`E11_EX2_Walsh_GF2_Spectral`** | **Yes** | 5.000 | 5.000 | **0.000** | **1015 / 0 / 0** | **197 / 4,752** | **1015 / 0** | 0 |
| **`E12_EX3_Toeplitz_Shift_Band`** | **Yes** | 0.654 | 0.654 | **0.029** | **1015 / 0 / 0** | **298 / 901** | **445 / 0** | 0 |
| **`E13_EX4_Hankel_Antidiag`** | **Yes** | 1.135 | 1.135 | **0.274** | **936 / 79 / 0** | **153 / 349** | **304 / 0** | 0 |
| **`E14_EX5_Coupled_Switch`** | **Yes** | 3.988 | 0.466 | **0.016** | **615 / 397 / 2** | **40 / 93** | **1001 / 390** | 0 |
| **`E15_EX6_Modulated_Gate`** | **Yes** | 2.998 | 1.750 | **0.249** | **875 / 132 / 8** | **123 / 421** | **846 / 35** | 0 |
| **`E16_EX7_Mixed_MultiGrammar`** | **Yes** | 5.033 | 0.315 | **0.015** | **1010 / 5 / 0** | **272 / 503** | **698 / 0** | 0 |
| **`E17_EX8_Adv_MultiNoise`** | **Yes** | 3.069 | 3.069 | **3.069** | 0 / 1016 / 0 | 1,077 / 1,077 | 0 / 0 | **0** |
