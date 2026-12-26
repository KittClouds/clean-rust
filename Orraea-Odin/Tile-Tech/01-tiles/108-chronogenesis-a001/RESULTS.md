# `CHRONOGENESIS-a001` · The Birth of Computational Time

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `chronogenesis-a001` (`a001`, Rev 4 sealed; Run 0 / Rev 1–3 preserved in history)
- **Status:** `completed` · **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit` (Antigravity AI; not human-adjudicated)
- **Preflight Donor Resolution:**
  - Canonical **"HARPER"** resolved directly to frozen **`HEPAR`** (`Orraea-Odin/hepar/`, Tile `#024` — zero invented substitute; `hepar/src.hepar_pow2_neg_q16` imported live for conserved zero-division adaptive pool allocation, alongside Pin/Shelf/Recycle economic residency and structural necessity).
  - Strictly inherits frozen `hephaestus/src`, `tilewires/src`, `tilewires-a002/src`, `heph-fano-mind-a001/src`, `vitalis/src`, `homeostasis/src`, `hepar/src`, `holotsugi/src`, and `holotsugi-qst/src` with **zero edits** to any frozen tree.

---

## 1. Execution, Hardware, Conservation & Verification Summary

| Metric | Verified Value |
| --- | --- |
| Nominal Full Factorial | **`12` schedulers × `11` geometries × `6` materials × `10` habitats = `7,920` cells** |
| Nominal Scale | **`32,440,320` episodes** (`4,096`/cell × `256` ticks) = **`8,304,721,920` (`8.30B`) ticks** |
| Extended Suite (`D2, D3, D8, 1024/4096/16384` ticks) | **`220` cells** · **`499,122,176` ticks** (total **`8,803,844,096` ticks**) |
| Hardware & Validation | `NVIDIA GeForce RTX 3080` (`12,091 MiB VRAM`) · **`0` Vulkan validation errors** |
| Static Arithmetic Hygiene (`src/*.odin` + GLSL) | **`float_hits=0`, `do_hits=0`, `div_hits=0`, `mod_hits=0`** |
| SPIR-V Shader (`chronogenesis.spv`) | `81,740 B` · `spirv-val --target-env vulkan1.3` clean (`944d23d1…`) |
| Unit Tests (`odin test`, bounds ON) | **`2 / 2` passed** (`8.29 ms`, `256/256` Holotsugi-4B/8B donor parity, `0` leaks, `0` bad frees) |
| GPU ↔ CPU Bit-Exact Parity Audit | **`0 / 4,096` mismatches** (exact 64-byte `Cg_Result_64` match across all factors & flags) |
| Energy Conservation Audit (Every Tick, Every Episode) | **`0` violations** across all **`32.44M+`** episodes (`E_i >= 0`, exact `init + inflow == avail + spent + retired`) |
| Wall / GPU Kernel Time | **`58,257 ms`** (`58.3 s`, `gpu_kern = 56,971.0 ms`; dual-run pass 2: `57,916 ms`, `4/4` stage roots + `ext_root` + `developmental_trace.json` + `FINAL_RECEIPT_ROOT` bit-exact!) |
| Independent Oracle (`verify_cg.py`) | **`CG_ORACLE_OK = True`** (`10 / 10` gates passed) |
| Final Receipt Root | `0x5d6263d716fd4f3f` |

### Four Geometry Stage Checkpoints + Extended Suite

| Artifact | Cells | Episodes / Ticks | Bytes | SHA-256 (prefix) | Stage Root |
| --- | ---: | ---: | ---: | --- | --- |
| `ckpt_s1_chain_ring.json` | 2,160 | 8,847,360 eps | 846,430 B | `839b0c618c8426b1` | `0x1193cff36b5c8d89` |
| `ckpt_s2_hub_serpent.json` | 1,440 | 5,898,240 eps | 569,605 B | `c9e9eac7b03d29bc` | `0x4da88723e4ad8353` |
| `ckpt_s3_mesh_bus.json` | 1,440 | 5,898,240 eps | 573,409 B | `a7613d7249472865` | `0x6efe016593283a63` |
| `ckpt_s4_fano_pg22.json` | 2,880 | 11,796,480 eps | 1,149,068 B | `e4d62f2d21d1bd67` | `0xb72e4cb00ae18443` |
| `d1_d8_and_lifetimes.json` | 220 | 499,122,176 ticks | 95,133 B | `26465bfa0e1c477e` | `0x5ca1cf4fcc6a05ed` |
| `developmental_trace.json` | 2 traces | `256` ticks × 2 (`G_SERPENT_7` `S11` `H2` & `H5`) | — | dual-run exact | — |

---

## 2. Scheduler Performance & Accuracy × Latency × Energy Pareto Frontier

Pooled across all `11` geometries × `6` materials × `10` habitats (`660` cells / `2,703,360` episodes per scheduler):

| Scheduler | Accuracy | Missed | Latency | Energy / Ep | Duty Cycle | Starvation | Acc / 1kE | Pareto? |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| `S0_CONTINUOUS` | 27.40% | 61.59% | 4.88 | 9,990.1 | 85.1% | 3.91% | 2.74 | No |
| `S1_FIXED_PERIODIC` | 36.84% | 51.52% | 5.16 | 5,218.7 | 25.0% | 0.20% | 7.06 | No |
| `S2_PRIORITY_STATIC` | **81.52%** | **7.90%** | **4.55** | 5,577.3 | 27.4% | 0.37% | **14.62** | **Yes** *(caveat in `NEGATIVE-RESULTS.md`)* |
| `S3_RANDOM_MATCHED` | 15.91% | 75.50% | 6.03 | 5,214.6 | 24.8% | 0.16% | 3.05 | No |
| `S4_PHYS_FIXED` (`000`) | 42.43% | 51.91% | 4.61 | **4,106.0** | 16.7% | 0.33% | 10.33 | **Yes** (min energy) |
| `S5_VITALIS` (`V`) | 64.70% | 26.71% | 4.61 | 5,503.0 | 26.5% | 0.36% | 11.76 | **Yes** |
| `S6_HEPAR` (`H`) | 48.61% | 44.68% | 4.66 | 4,636.3 | 20.9% | 1.61% | 10.48 | **Yes** |
| `S7_HOMEOSTASIS` (`M`) | 55.85% | 34.69% | 5.19 | 4,464.3 | 22.3% | **0.08%** | **12.51** | **Yes** (top adaptive eff.) |
| `S8_VITALIS_HEPAR` (`V+H`) | **66.22%** | **23.52%** | 4.64 | 5,897.9 | 30.1% | 2.26% | 11.23 | No *(dominated by S2)* |
| `S9_VITALIS_HOMEO` (`V+M`) | 53.82% | 35.62% | 5.09 | 4,554.1 | 22.9% | **0.05%** | 11.82 | **Yes** |
| `S10_HEPAR_HOMEO` (`H+M`) | 49.54% | 41.20% | 5.22 | 4,435.9 | 21.3% | 0.11% | 11.17 | **Yes** |
| `S11_FULL_PHYSIOLOGY` (`V+H+M`) | 49.50% | 40.81% | 5.13 | 4,519.0 | 22.1% | 0.22% | 10.95 | **Yes** (best on 16,384-tick lifetimes) |

- Every adaptive faculty (`S5..S11`) substantially beats `S0_CONTINUOUS` (`+21.2` to `+38.8 pp`), `S3_RANDOM_MATCHED` (`+32.7` to `+50.3 pp`), `S1_FIXED_PERIODIC` (`+11.8` to `+29.4 pp`), and `S4_PHYS_FIXED` (`+6.2` to `+23.8 pp`).
- `S8_VITALIS_HEPAR` is the #1 adaptive accuracy mechanism (`66.22%`), while `S7_HOMEOSTASIS` is the #1 adaptive efficiency mechanism (`12.51` acc/1kE, `0.08%` starvation) and `S11_FULL_PHYSIOLOGY` wins long developmental lifetimes (`1,024 / 4,096 / 16,384` ticks) and `H8_FEVER` (`46.3%` vs `S4 35.2%` & `S0 5.0%`).

---

## 3. All 11 Inherited Geometries (Including Losing Chains, Rings & Serpent)

| Geometry | Wires | `S0_CONTINUOUS` | `S1_FIXED_PERIODIC` | `S11_FULL_PHYSIOLOGY` | `S11` Duty | `S11` Energy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `G_CHAIN_7` | 6 | 35.6% | 0.0% | **35.5%** *(at `2.7×` less E)* | 20.0% | 3,420 |
| `G_RING_DIR_7` | 7 | 35.5% | 0.0% | **33.8%** *(at `2.6×` less E)* | 20.8% | 3,607 |
| **`G_SERPENT_7`** | **10** | 10.3% | 0.0% | **32.9%** (`3.2×` `S0`!) | 20.8% | 3,888 |
| **`FANO_SPARSE_PRUNED_10`** | **10** | 9.9% | 1.1% | **40.4%** (`4.1×` `S0`, `+7.5 pp` > Serpent!) | 21.6% | 3,919 |
| `G_STAR_BIDIR_7` | 12 | 4.2% | 73.6% | **74.4%** | 20.6% | 4,055 |
| `G_RING_BIDIR_7` | 14 | 29.9% | 62.7% | 51.1% | 23.7% | 4,518 |
| `FANO_DIR_14` | 14 | 30.2% | 47.9% | 43.3% | 22.3% | 4,343 |
| **`FANO_CYCLIC_21`** | **21** | 51.7% | 47.7% | **61.6%** (`+17.9 pp` > `FANO_BIDIR_28`!) | 23.9% | 5,075 |
| `G_SPIDER_MESH_7` | 21 | 52.0% | 47.8% | **62.6%** | 24.9% | 5,238 |
| `FANO_BIDIR_28` | 28 | 31.0% | 59.9% | 43.7% | 21.1% | 5,254 |
| `G_BUS_K7` | 42 | 11.0% | 64.6% | **65.3%** | 23.2% | 6,393 |

**Key Geometric Discovery:** On `S11`, sparse 10-wire `G_SERPENT_7` (`32.9%`) and `FANO_SPARSE_PRUNED_10` (`40.4%`) grow coherent multi-hop rhythms where `S1_FIXED_PERIODIC` gets `0.0–1.1%`, and `FANO_CYCLIC_21` (`61.6%`) outperforms denser `FANO_BIDIR_28` (`43.7%`) by **`+17.9 pp`** because excess bidirectional edges amplify spurious chatter and fever overloads.

---

## 4. Discriminating Experiments (`D1`–`D8`) & Long Developmental Lifetimes

### D1 · Acquired Rhythm
- Under matched or lower energy expenditure than `S1_FIXED_PERIODIC` (`5,219 E`, `25.0%` duty) and `S3_RANDOM_MATCHED` (`5,215 E`, `24.8%` duty), adaptive physiology (`S7`: `55.85%` @ `4,464 E`; `S11`: `49.50%` @ `4,519 E`; `S5`: `64.70%` @ `5,503 E`) decisively outperforms fixed (`36.84%`) and random (`15.91%`) scheduling across `H0..H9`.

### D2 · Developmental Personality (`H9_CHILDHOOD`, Identical Held-Out Test Stream)
- Genetically identical `S11` organisms raised in `Eclipse` vs `Fever` acquire distinct persistent rhythms (`duty 17.19% / IBI 6.66` vs `duty 26.16% / IBI 4.49`) and diverge by `-1.281 pp` (`45.99%` vs `47.27%`) on the identical held-out test stream — `4.1×` larger accuracy divergence than fixed `S4` (`-0.315 pp`), though both retain modest behavioral carryover (reported honestly as partial/modest effect).

### D3 · Protected Dormancy (`T0`–`T5` Corruption Sweep, Exact Distinct Bit Flips)

| Material | Bytes/Organ | Dorm Cost | `k = 1` | `k = 2` | `k = 3` | **`k = 4`** | **`k = 6`** | **`k = 8`** |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `T0_ORDINARY_REG` | 1 B | 0 | 2.24% | 1.15% | 0.50% | **0.80%** | 1.04% | 47.26%* |
| `T1_REDUNDANT_TMR` *(4 B ctrl)* | **4 B** | 1 | 99.15% | 78.07% | 51.24% | **30.63%** | 10.84% | **3.87%** |
| **`T2_HOLOTSUGI_4B`** *(4 B matched)* | **4 B** | 1 | **99.83%** | **99.82%** | **99.86%** | **99.84%** (`+69.21 pp` > TMR!) | **81.35%** | **4.98%** *(d=12 cliff)* |
| `T4_REVERSIBLE_4B` *(4 B matched)* | **4 B** | 1 | 97.39% | 13.08% | 4.28% | **1.80%** | 0.38% | **0.10%** |
| **`T3_HOLOTSUGI_8B`** *(unequal)* | **8 B** | 1 | **99.99%** | **99.99%** | **99.98%** | **99.99%** | **100.00%** | **99.99%** (`d=24`!) |
| `T5_DIST_PROTECTED` *(unequal)* | 16 B | 2 | **99.98%** | **99.98%** | **99.99%** | **99.98%** | **99.99%** | **99.98%** *(higher dorm E drag)* |

### D4 · Coalition Formation (`H6_COALITION`)
- Without any prescribed synchronization policy, `S8_VITALIS_HEPAR` achieves **`50.22%`** coalition-verified accuracy (`29.40%` coalition ticks) vs `S4_PHYS_FIXED` (`40.00%`), `S0_CONTINUOUS` (`17.62%`), `S3_RANDOM_MATCHED` (`10.62%`), and `S1_FIXED_PERIODIC` (`0.00%`).

### D5 · Complete `2^3` Physiology Interaction (`S4..S11` Exact Yates Decomposition)
- **Accuracy (pp):** `MEAN = 53.83`, **`VITALIS = +9.454`**, `HEPAR = -0.730`, `HOMEO = -3.312`, `V×H = -0.668`, **`V×M = -10.485`** *(antagonism)*, `H×M = -4.586`, **`V×H×M = +1.662`** *(3-way synergy)*.
- **Efficiency (`acc / 1kE`):** `MEAN = 11.28`, `VITALIS = +0.316`, `HEPAR = -0.646`, **`HOMEO = +0.662`**, `V×H×M = +0.289`.
- **Finding:** `VITALIS` drives responsiveness/accuracy (`+9.45 pp`), `HOMEOSTASIS` drives efficiency (`+0.662`) and eliminates starvation (`0.33% → 0.08%`, `S9 = 0.05%`), and their 2-way conflict (`V×M = -10.49 pp`) is partially rescued by the 3-way `V×H×M` coupling (`+1.66 pp`).

### D6 · Scheduling Reversal (`H5_ARRHYTHMIA`)
- Across randomized unannounced tempo shifts, `S11` achieves **`56.9%`** vs `S4` (`46.3%`), `S1` (`42.4%`), and `S0` (`20.6%`).

### D7 · Silence vs Death (`H4_ECLIPSE` & `H7_FAMINE`)
- On `H4_ECLIPSE`, `S0` burns `5,705 E` at `51.1%` duty (`5.36%` starvation) for **`0.6%`** accuracy and `1.5%` dormant retention, whereas **`S5_VITALIS` (`37.1%` @ `15.6%` duty, `69.5%` retention)** and **`S11` (`32.8%` @ `14.0%` duty, `0.98%` starvation, `68.8%` retention)** achieve true efficient dormancy rather than death.
- On `H7_FAMINE`, `S5_VITALIS` hits **`79.3%`** (`60.0%` retention) and `S11` hits **`54.1%`** with **`0.09%`** starvation (vs `S0` `31.7%`, `2.97%` starvation, `10,276 E`).

### D8 · Causal Necessity (`S11` vs `S4` Null Control)
- On fixed `S4_PHYS_FIXED`: `FREEZE_PLASTIC` and `RESET_MID` change accuracy by **`0.000 pp`** and energy by **`0.0`** (clean null control).
- On adaptive `S11_FULL_PHYSIOLOGY`:
  - `D8_SWAP_STATE` degrades late accuracy **`47.72% → 45.16%` (`-2.56 pp`)** and raises energy (`9,688 → 9,860`).
  - `D8_FREEZE_PLASTIC` causes a **`+30.0%` energy blowup (`9,688 → 12,590 E`)** and duty surge (`25.1% → 36.4%`), dropping energy efficiency by **`-21.0%` (`5.29 → 4.18` acc/1kE)** while raising late accuracy `+3.33 pp` — directly demonstrating that acquired homeostatic physiology is causally responsible for energy discipline!

### Long Developmental Lifetimes (`1,024 / 4,096 / 16,384` Ticks)

| Lifetime | `S0_CONTINUOUS` | `S1_FIXED_PERIODIC` | `S4_PHYS_FIXED` | **`S11_FULL_PHYSIOLOGY`** |
| --- | ---: | ---: | ---: | ---: |
| `1,024` ticks | 23.1% (`43.0 E/t`) | 44.6% (`24.4 E/t`) | 42.4% (`21.4 E/t`) | **55.4%** (`22.0 E/t`) |
| `4,096` ticks | 22.7% (`42.7 E/t`) | 44.6% (`24.4 E/t`) | 42.3% (`21.4 E/t`) | **53.5%** (`21.9 E/t`) |
| **`16,384` ticks** | 22.6% (`42.7 E/t`) | 44.6% (`24.4 E/t`) | 42.8% (`21.3 E/t`) | **51.8%** (`21.5 E/t`, **`+9.0 pp` > `S4`, `+7.1 pp` > `S1` at `-11.8%` E!**) |
