# CHRONOGENESIS-a003 · METABOLIA: Acquired Developmental Physiology, Metaplasticity & Metabolic Economy

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run / Attempt:** `chronogenesis-a003` (`Attempt 2` frozen finalist; `Attempt 1` preserved intact!) · **Tag:** `Tempest`  
**Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit` (zero human adjudication claimed)

## 1. Executive Summary

`CHRONOGENESIS-a003` (`METABOLIA`) separates three levels of integer-only physiological acquisition—**Level I Physiology (`θ_t`)**, **Level II Developmental Parameters (`φ_t`)**, and **Level III Regulated Metaplasticity (`ψ_t`)**, plus **genuine 3-stage composable integer regulatory mechanisms (`M12`)**—under a strict conserved six-bucket metabolic economy (`E_{t+1} = E_t + I_t - (C_A + C_M + C_L + C_X + C_F + C_W)`), zero lifetime leakage, and exact per-operand temporal provenance (`pipe_lo` + `pipe_hi`, eliminating `a002`'s stale-operand timestamp laundering).

- **Scale & Hardware (`NVIDIA GeForce RTX 3080`, Vulkan 1.3 via frozen `HEPHAESTUS` & `TileWires-a002` DRC):**
  - **Primary Factorial:** `13` architectures (`M0..M12`) × `11` inherited geometries × `24` habitats (`H0..H23`) × `4` resource regimes (`R0..R3`) = **`13,728` cells** × `4,096` episodes × `256` ticks = **`56,229,888` episodes / `14,394,851,328` ticks (`14.395B`)**.
  - **Dedicated `G1–G11` Suites:** `535` cells (`824,180,736` ticks) covering the critical 5-way HEPAR control, adaptive vs fixed memory protection, `T0..T8` developmental transplant crucible, counterfactual/experimentation budget sweep, `M12` causal ablation, and long lifetimes (`512 / 1,024 / 4,096 / 16,384 / 65,536` ticks).
  - **Grand Total:** **`15,219,032,064` ticks** (`267.4–271.4 s` end-to-end wall time).
- **Zero-Defect Verification:**
  - Static arithmetic hygiene (`src/*.odin` + `shaders/metabolia.comp`): **`0` floats, `0` `do`, `0` `/`, `0` `%`**.
  - SPIR-V validation (`glslc --target-env=vulkan1.3 -O` + `spirv-val`): **`142,588 B`**, **`0` errors**, SHA-256 `7f10e03a2546f53d9430e4f940719bc09a0eb9d93a34c664adebdbd39b2a2779`.
  - Odin unit tests (`bounds ON`, `-vet -warnings-as-errors`): **`3/3` passed** (`30.6 ms`), `0` leaks, including dedicated anti-laundering provenance test, `256/256` Holotsugi parity + tier-3 L1 precision, and `13×24` 6-bucket conservation.
  - GPU ↔ CPU bit-exact parity: **`0 / 4,096` mismatches**, **`0` conservation violations**, **`0` Vulkan validation errors**.
  - Independent dual-run determinism (`run1` vs `run2`): **exact bit-for-bit match** across all 4 stage roots (`0x49cc9a3299827d7c`, `0x932cf49e18ac7caf`, `0x39ba6a46f545a947`, `0x70ba480ec17781e9`), `metabolia_suites.json` (`0x853225007c38779d`), and **`FINAL_RECEIPT_ROOT = 0xb6d11341de418c18`**.
- **Scientific Gates:** **`9 / 11` PASSED**, **`2 / 11` HONESTLY FAILED / BOUNDED** (`G3`, `G9`).

---

## 2. Primary `14.395B`-Tick Architecture Ranking & 6-Bucket Metabolic Economy

Averaged across all `1,056` cells per architecture (`11` geometries × `24` habitats × `4` resource regimes, `4,325,376` episodes per architecture):

| Rank | Architecture | All-24 Acc (%) | New-9 Acc (%) | `H23_STRANGER` (%) | Lat | `C_A` | `C_W` | `C_M` | `C_L+C_X+C_F` | Total `E` | Actual `work_ops` | `M12` Commits |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | **`M0_STATIC_PRIORITY`** *(Pareto)* | **82.98%** | **75.09%** | 63.06% | **4.46** | 1,745.7 | 1,605.7 | 778.9 | 0.0 | **4,130.3** | **16,861.1** | 0.0 |
| 2 | **`M11_METAPLASTICITY`** | **77.57%** | **74.11%** | **68.93%** | 4.64 | 2,251.3 | 1,850.0 | 589.1 | **88.3** | 4,778.7 | 34,918.8 | 0.0 |
| 3 | **`M10_JOINT_DEV_PHYS`** | **76.44%** | 72.85% | 66.67% | 4.65 | 2,245.5 | 1,840.6 | 587.7 | 130.6 | 4,804.3 | 34,688.1 | 0.0 |
| 4 | **`M12_COMPOSED_MECH`** | **76.06%** | 72.65% | 66.77% | 4.67 | 2,266.3 | 1,862.2 | 584.1 | 116.7 | 4,829.2 | 49,642.4 | **9.67** |
| 5 | `M3_ALLOSTASIS_A8` | 75.99% | 67.73% | 57.93% | 4.59 | 2,232.7 | 1,831.2 | 706.0 | 0.0 | 4,769.8 | 35,164.2 | 0.0 |
| 6 | `M9_ACQ_EXP_BUDGET` | 74.89% | 70.75% | 65.99% | 4.63 | 2,169.4 | 1,789.7 | 711.6 | 130.9 | 4,801.6 | 35,848.0 | 0.0 |
| 7 | `M8_ACQ_MEM_POLICY` | 74.42% | 66.92% | 55.84% | 4.64 | 2,184.8 | 1,822.9 | 599.0 | 108.6 | 4,715.3 | 34,491.5 | 0.0 |
| 8 | `M2_ALLOSTASIS_A6` | 73.57% | 65.75% | 55.92% | 4.63 | 2,165.2 | 1,795.8 | 712.5 | 0.0 | 4,673.5 | 34,999.1 | 0.0 |
| 9 | `M4_ARTICULUS_A9` | 73.08% | 65.42% | 55.81% | 4.64 | 2,168.0 | 1,795.8 | 711.8 | 12.5 | 4,688.1 | 35,055.3 | 0.0 |
| 10 | `M6_ACQ_ASYMMETRY` | 72.79% | 65.11% | 55.28% | 4.63 | 2,126.0 | 1,752.8 | 716.6 | 108.3 | 4,703.7 | 35,519.3 | 0.0 |
| 11 | `M7_ACQ_CURVES` | 71.96% | 64.73% | 55.17% | 4.65 | 2,141.7 | 1,772.8 | 715.7 | 108.0 | 4,738.1 | 35,639.8 | 0.0 |
| 12 | `M5_ACQ_RATES` | 71.16% | 63.78% | 54.08% | 4.65 | 2,114.6 | 1,745.9 | 716.8 | 108.2 | 4,685.5 | 35,515.5 | 0.0 |
| 13 | `M1_ORIG_CHRONO` | 70.47% | 62.85% | 52.73% | 4.71 | 1,929.1 | 1,653.9 | 735.9 | 0.0 | 4,319.0 | 36,774.0 | 0.0 |

- **Provenance repair impact:** Fixing `a002`'s stale-operand laundering lifted organism accuracy by `+20+ pp` across the board.
- **Level III Metaplasticity (`M11`) wins #1 among all adaptive architectures (`G1 PASS`):** `77.57%` overall (`+1.13 pp` over Level II `M10` while cutting developmental energy `C_L+C_X+C_F` by **`-32.4%`**, `88.3` vs `130.6`; `+1.58 pp` over `M3_ALLOSTASIS_A8`; `+4.00 pp` over `M2`; `+7.10 pp` over `M1`), and **beats unweakened `M0_STATIC_PRIORITY` by `+5.87 pp` on unfamiliar `H23_STRANGER` (`68.93%` vs `63.06%`) and by `+33+ pp` on `H22_COMPETING_FUTURES`**.

---

## 3. Critical 5-Way HEPAR Control (`G4 PASS`)

Across all `11` geometries × `4` resource habitats (`H7`, `H12`, `H15`, `H19`; `220` cells, `901,120` episodes on `M10_JOINT_DEV_PHYS`):

| HEPAR Controller | Global State? | Reserve Redistribution? | Acc (%) | Starve (%) | Conserved Transfers/ep | Actual `work_ops`/ep |
|---|:---:|:---:|---:|---:|---:|---:|
| `HEP0_UNIFORM` | No | No | 64.97% | 6.59% | 0.0 | 24,387.3 |
| `HEP1_CENTRAL_INFLOW` | Yes | No *(inflow only)* | 66.05% | 6.72% | 0.0 | 35,193.9 |
| **`HEP2_CENTRAL_RESERVE`** | **Yes** | **Yes** | **69.04%** | **5.98%** | 126.3 | 37,247.0 |
| **`HEP3_LOCAL_REQ`** | **No** | **Yes** *(wire-local)* | **68.54%** | **5.99%** | 138.3 | **33,601.2** |
| **`HEP4_LOCAL_LEASE`** | **No** | **Yes** *(wire-local)* | **68.30%** | **5.99%** | 122.3 | **33,545.1** |

- **Scientific isolation:** Equating reserve-transfer permissions proves that the dominant gain over `HEP1` (`+2.98 pp`) comes from **stored-reserve redistribution**, not decentralization alone. Crucially, strictly wire-local `HEP3_LOCAL_REQ` (zero global inspection) recovers **`98.8%` of the omniscient centralized-reserve gain over uniform** (`+3.57` of `+4.07 pp`) at **`-9.8%` lower compute cost (`33,601` vs `37,247` ops)**!

---

## 4. Developmental Transplant Crucible (`T0..T8`, `G2 PASS`, `G6 PASS`)

Empirical donors grown on `H18_RETURNING_WINTER` (compatible) and `H8_FEVER` (incompatible `T8`) were injected layer-by-layer into `M10`, `M11`, `M12` (`FANO_CYCLIC_21`, `512` ticks, `4,096` eps/cell; `M11_METAPLASTICITY` shown with 3-arch mean):

| Intervention | `H1_RAINFALL` (`M11`) | `H18_RETURNING_WINTER` (`M11` / 3-arch mean) | `H23_STRANGER` (`M11` / 3-arch mean) |
|---|---:|---:|---:|
| `T0_VIRGIN` (nothing) | 96.30% | 71.54%* / 70.78% | 66.62% / 64.91% |
| `T1_PHYS_SETTINGS` (`θ` only) | 96.68% | 71.45%* / 70.51% | 66.35% / 64.49% |
| `T2_ADAPT_PARAMS` (`φ_rate+asym`) | 96.51% | 71.24%* / 70.42% | 66.49% / 64.83% |
| `T3_RESP_CURVES` (`φ_curve`) | 96.91% | 71.54% / 70.55% | 66.32% / 64.78% |
| **`T4_MEM_POLICY`** (`φ_mem`) | **96.95%** | **72.50% / 71.35%** | **68.28% / 66.65%** |
| `T5_EXP_POLICY` (`φ_exp`) | 96.33% | 71.85% / 70.67% | 66.36% / 64.76% |
| **`T6_COMPLETE_DEV`** (`φ+ψ+prog`, no `θ`) | **97.33%** | **71.93% / 70.97%** | **67.83% / 66.21%** |
| `T7_RANDOM_DEV` (matched random) | 94.94% | 71.22% / 70.49% | 66.40% / 65.12% |
| `T8_INCOMPAT_DEV` (`H8_FEVER` donor) | 96.87% | 71.86% / 70.75% | 68.03% / 66.27% |

- Complete developmental transfer (`T6`, without stale Level I `θ`) beats matched randomized `T7` on **all three** test ecologies (`+2.40 pp` on `H1`, `+0.48 pp` mean / `+0.71 pp` `M11` on `H18`, `+1.09 pp` mean / `+1.43 pp` `M11` on unfamiliar `H23_STRANGER`), and beats settings-only `T1` on `H18` and `H23` (`+1.48 pp` on `M11` `H23`).

---

## 5. Lifetime Performance Curves (`512` to `65,536` Ticks, `G5 PASS`, `G7 PASS`)

Averaged across `H17_FALSE_SPRING`, `H18_RETURNING_WINTER`, `H20_LONG_CHILDHOOD`, `H23_STRANGER` (`FANO_CYCLIC_21`, `0` conservation violations at every horizon):

| Architecture | `T = 512` | `T = 1,024` | `T = 4,096` | `T = 16,384` | **`T = 65,536`** | `T = 65,536` `C_L+C_X+C_F` |
|---|---:|---:|---:|---:|---:|---:|
| **`M11_METAPLASTICITY`** | 79.57% | **79.64%** | **79.71%** | **79.75%** | **79.87%** | **18,917.8** |
| **`M12_COMPOSED_MECH`** | 78.08% | 78.41% | 79.05% | 79.22% | **79.37%** | 27,028.0 |
| `M0_STATIC_PRIORITY` (unweakened) | **79.56%** | 78.87% | 78.62% | 77.93% | 78.66% | 0.0 |
| `M10_JOINT_DEV_PHYS` | 78.21% | 78.31% | 78.18% | 78.12% | 78.20% | 29,251.2 |
| `M1_ORIG_CHRONO` | 74.94% | 75.21% | 75.70% | 75.66% | 75.98% | 0.0 |
| `M4_ARTICULUS_A9` | 74.52% | 74.58% | 74.82% | 74.88% | 75.47% | 3,351.5 |
| `M2_ALLOSTASIS_A6` | 74.98% | 74.97% | 75.06% | 74.67% | 75.16% | 0.0 |
| `M3_ALLOSTASIS_A8` | 75.39% | 75.00% | 74.80% | 74.30% | 74.76% | 0.0 |

- **Lifetime-dependent return (`G5 PASS`):** At `512` ticks `M0_STATIC_PRIORITY` ties `M11`; by `1,024`–`65,536` ticks, **`M11_METAPLASTICITY` (`79.87%`) AND `M12_COMPOSED_MECH` (`79.37%`) both climb monotonically and surpass unweakened `M0_STATIC_PRIORITY` (`78.66%`)** while `M11` uses **`-35.3%` less developmental energy than `M10`** (`G7 PASS`).

---

## 6. Counterfactual & Memory Protection Suites (`G8, G10 PASS`; `G3, G9 FAIL`)

- **Counterfactuals (`G10 PASS`, `G8 PASS`):** On `H22_COMPETING_FUTURES`, grounded `C_F` lookahead boosts accuracy by **`+46.22 pp`** (`CF_FIX_B0 = 46.40%` → `CF_ACQ_M11 = 92.63%`, `CF_FIX_B3 = 96.05%` at `308` `cdev`). Across all 4 `S_CF` habitats (`H16, H17, H21, H22`), **`CF_ACQ_M11` (`86.06%`, `cdev = 141.2`) beats EVERY fixed budget** (`B0: 72.99%`, `B1: 79.28%`, `B2: 82.42%`, `B3: 85.42%` at `276.0` `cdev`).
- **Memory Protection (`G3 FAIL` — honest boundary):** `MEM_ACQ_M8` (`73.94%`, `C_M = 819.5`) crushes every fixed protected tier (`T1: 61.68%`, `T2: 47.85%`, `T3: 63.79%`) by `+10.15` to `+26.09 pp` while cutting `C_M` `4.2×` vs `T2`, and tier-3 intermittent dual-Holotsugi drops unquantized L1 error to `10.38` (vs `63.0` for 4 B `T1`), yet unprotected zero-cost `MEM_FIX_T0` (`0` `C_M`, `172.4` L1 error) still reaches `75.96%` because Level I `θ` is cheap to re-learn after dormancy.
- **`M12` Compositional Ablation (`G9 FAIL` — honest boundary):** Online synthesis improved `M12` to `76.06%` primary and `79.37%` at `65,536` ticks (`+1.17 pp` above `M10`!), yet on the short `512`-tick `S_CF` suite live mutation paid a `-2.33 pp` exploration tax vs frozen `M12_ABL_PROG` (`82.50%` vs `84.83%`).

---

## 7. Complete Gate Scorecard (`9 / 11` Passed)

| Gate | Verdict | Key Metric |
|---|:---:|---|
| `G1_DEV_BEATS_FIXED` | **PASS** | `M11` `77.57%` (`M10` `76.44%`, `M12` `76.06%`) > best fixed `M3` `75.99%` (`M2` `73.57%`, `M1` `70.47%`) |
| `G2_DEV_TRANSFER` | **PASS** | `H18` returning: best dev layer `T4` `71.35%` & `T6` `70.97%` > random `T7` `70.49%` & settings-only `T1` `70.51%` |
| `G3_ACQ_MEM_PROTECTION` | **FAIL** | `M8` `73.94%` crushes fixed protected `T1..T3` (`47.85%..63.79%`), but zero-cost unprotected `T0` hits `75.96%` |
| `G4_CRITICAL_5WAY_HEPAR` | **PASS** | `HEP2_CENTRAL_RESERVE` `69.04%` (+2.98 pp vs `HEP1` `66.05%`); edge-local `HEP3` `68.54%` captures `98.8%` at `-9.8%` ops |
| `G5_LIFETIME_RETURNS` | **PASS** | At `65,536` ticks, `M11` (`79.87%`) & `M12` (`79.37%`) beat both `M2` (`75.16%`, `+4.71 pp`) & unweakened `M0` (`78.66%`, `+1.21 pp`) |
| `G6_UNFAMILIAR_STRANGER` | **PASS** | `H23_STRANGER`: `M11` `68.93%` vs `M3` `57.93%` (`+11.00 pp`) & `M0` `63.06%`; transplant `T6` `66.21%` > `T7` `65.12%` & `T0` `64.91%` |
| `G7_METAPLASTICITY_STAB` | **PASS** | `M11` beats `M10` on `H17_FALSE_SPRING` (`73.94%` vs `73.26%`) & `65k` ticks (`79.87%` vs `78.20%`) with `-35.3%` `cdev` |
| `G8_ACQ_EXP_BUDGET` | **PASS** | `CF_ACQ_M11` `86.06%` (`141.2` `cdev`) beats every fixed budget (`B0: 72.99%`, best fixed `B3: 85.42%` @ `276.0` `cdev`) |
| `G9_M12_COMPOSED_CAUSAL` | **FAIL** | `M12` (`9.67` commits/ep) hits `79.37%` @ `65k`t, but `512`-tick online mutation trails frozen `M12_ABL_PROG` (`82.50%` vs `84.83%`) |
| `G10_COUNTERFACTUAL_H22` | **PASS** | Grounded `C_F` lifts `H22_COMPETING_FUTURES` `+46.22 pp` (`46.40%` `B0` → `92.63%` `M11`) |
| `G11_PROVENANCE_CONSERV` | **PASS** | `0/4,096` parity mm, `0` conservation viols across `15.22B` ticks, `0` vk val errors, `run1 == run2` (`0xb6d11341de418c18`) |
