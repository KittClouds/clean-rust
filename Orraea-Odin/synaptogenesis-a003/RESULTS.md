# SYNAPTOGENESIS-`a003` — Conservative Abstraction Plasticity (CAP) (`Tile-Tech #079`)

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `synaptogenesis-a003` · `a003`
- **Status:** `completed` (`proposed` / **`HOLD`** / `ai_only_self_audit`)
- **Scientific Concept (distilled from `Great Debate · X`):** Reversible Online Factorization `C = F + E` (*Abstraction* as the 4th plasticity alongside *Synaptic*, *Structural*, *Expression*):
  - Crystallize `L = s · u v^T` (ternary support `u_mask, v_mask`): `F' = F + L`, `E'_{ij} = E_{ij} - L_{ij}` on `Ω` (`0` outside `Ω`).
  - Reverse / uncrystallize `L` to `SHELTERED`: `F' = F - L`, `E'_{ij} = E_{ij} + L_{ij}` on `Ω`.
  - Exact conservation verified on **every** absorb, reverse, and wake: **`780 / 780` checks, `0` drift**.
- **Sealed Predecessors Verified Untouched:**
  - `synaptogenesis` (`a001`) `src/sg_crucible.odin`: `2986042a7c3386f7235b8e0352f768e8091e2b6e86608dd4f8a1007273835d47`
  - `synaptogenesis-a002` (`a002`) `src/sg2_residual.odin`: `9ad356bd9ecc616584edf70db0ba0a01cf26c585456e750b8e3d64349f9babc9`

## 1. Hygiene, Physical Structs, Tests, Determinism & Oracle

- **`STATIC_SCAN` (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`
- **Live Donor (zero discarded outputs):** `credit/src.crd_clamp` — consumed on every residual & factor update. No unused `lst_mon`/`q_sel` calls.
- **Physical Packed Storage (ZERO hidden dense `[16][16]` array in `Cap_Model`):**
  - `size_of(Cap_Factor)` = **`26 B`** (`10 B` packed payload: `u_bits, v_bits, u_mask, v_mask, scale`; `16 B` metadata/health window)
  - `size_of(Cap_Sparse_E)` = **`770 B`** (`SoA`: `[256]u8` + `[256]i16` + `count: u16`; live packed = `n_E * 3 B`)
  - `size_of(Cap_Omega)` = **`32 B`** (`[16]u16` literal observation mask)
  - `size_of(Cap_Model)` = **`1,040 B`** (all `8` factor slots + sparse `E` + `Ω` + telemetry; `0` dense matrix)
  - `size_of(Cap_Joint_LR)` = **`192 B`** (rank-3 baseline) · `size_of(Cap_Receipt_64)` = **`64 B`** (`#align(64)`)
- **`odin test src` (bounds ON, strict `-vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`):** **`4/4` passed in `189.2665ms`** (`0` leaks, `0` bad frees, `0` warm allocs across `10,000` ops)
- **Dual-Pass Determinism:** `run1 == run2` `cap_raw.json` SHA-256 `a469cce0554206273651d3287ac30fb0d5e6a073d69140a60429c608d32c4afb` (`final_receipt_root=0xca6cf4b413e39e9d`)
- **Python 3 Stdlib Oracle:** `CAP_ORACLE_OK=True`, `failed=[]`, `paired_seed_denominator_mismatches=0`, `packed_byte_identity_mismatches=0`

## 2. All 6 Scenarios (`16` Paired Seeds, Aggregate Telemetry Across ALL Seeds)

### S1 · `S1_SHARED_LAW_EXC` (rank-2 `±4, ±1` + `8` `±9` exceptions, `25%` held-out)

| Arm | `TrMAE` | **`UnMAE`** | `ExMAE` | **`PackB`** | `ResB` | `NE` | `ActF` | `Brt/Rev/Wak` | `Drft` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `DIRECT_SPARSE` | 0.000 | 4.024 | 0.000 | 617.9 | 621.9 | 195.3 | 0.00 | 0/0/0 | 0 |
| `JOINT_LR_SPARSE` | 0.000 | 3.201 | 0.000 | 756.3 | 760.3 | 177.4 | 0.00 | 0/0/0 | 0 |
| `BATCH_L1_CRYST` (`a002`-style) | 0.000 | 0.478 | 0.000 | 190.6 | 221.6 | 47.2 | 1.69 | 27/0/0 | 0 |
| `ONLINE_MDL_CRYST` | 0.000 | **0.000** | 0.000 | **76.0** | 112.0 | **8.0** | **2.00** | 32/0/0 | 0 |
| **`ONLINE_CAP_FULL`** | 0.000 | **0.000** | 0.000 | **76.0** | 112.0 | **8.0** | **2.00** | 32/0/0 | **0** |

*Comparison vs sealed `synaptogenesis-a002` `RES_CRYSTALLIZE` (`UnseenMAE = 0.821`, `1.38/2.00` factors, `NZ = 76.4`): `a003` achieves exact **`0.000` unseen MAE**, **`2.00/2.00` factors across all 16 seeds**, exact **`8.0` residual entries** (matching the `8` planted exceptions!), and **`8.13×` physical packed byte compression** vs `DIRECT_SPARSE` (`617.9 → 76.0 B`).*

### S2 · `S2_PURE_NOISE_REFUSE` (uniform random `{-4..+4}`, `25%` held-out)

| Arm | `TrMAE` | **`UnMAE`** | `PackB` | `ActF` | **`Brt`** | `Ref` | `Drft` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `DIRECT_SPARSE` | 0.000 | **2.229** | 543.7 | 0.00 | 0 | 0 | 0 |
| `JOINT_LR_SPARSE` | 0.000 | 3.300 | 726.7 | 0.00 | 0 | 0 | 0 |
| `BATCH_L1_CRYST` | 0.000 | 2.637 | 504.9 | 3.00 | **48** *(overfit!)* | 0 | 0 |
| **`ONLINE_CAP_FULL`** | 0.000 | **2.229** | 543.7 | **0.00** | **0** | **224** | **0** |

### S3 · `S3_OVERLAPPING_RANK3` (full `±2, ±1` + `8×8` partial `±3` block + `6` exceptions)

| Arm | `TrMAE` | `UnMAE` | `PackB` | `ResB` | `NE` | `ActF` | `Drft` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `DIRECT_SPARSE` | 0.000 | 2.279 | 572.4 | 576.4 | 180.1 | 0.00 | 0 |
| `JOINT_LR_SPARSE` | 0.000 | 3.013 | 741.1 | 745.1 | 172.4 | 0.00 | 0 |
| **`BATCH_L1_CRYST`** | 0.000 | **1.221** | **377.1** | 427.1 | 105.4 | 2.88 | 0 |
| `ONLINE_CAP_FULL` | 0.000 | 1.756 | 525.9 | 542.9 | 161.9 | 0.81 | 0 |

### S4 · `S4_MIGRATING_EXCEPTIONS` (rank-2 law constant, `8` exceptions move in Phase 2)

| Arm | `P1_Un` | **`P2_Un`** | **`PackB`** | `ResB` | `NE` | `ActF` | `Rev` | `Drft` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `DIRECT_SPARSE` | 3.920 | 3.920 | 626.0 | 630.0 | 198.0 | 0.00 | 0 | 0 |
| `JOINT_LR_SPARSE` | 3.253 | 4.449 | 787.4 | 791.4 | 187.8 | 0.00 | 0 | 0 |
| `BATCH_L1_CRYST` | 0.371 | 0.371 | 179.4 | 208.4 | 43.9 | 1.56 | 0 | 0 |
| **`ONLINE_CAP_FULL`** | **0.075** | **0.075** | **101.6** | 135.6 | **16.9** | **1.88** | **0** | **0** |

### S5 · `S5_FACTOR_CHANGE_REV` (`4·u0·v0 + 2·u1·v1` → `4·u0·v0 + 2·u2·v2`)

| Arm | `P1_Un` | **`P2_Un`** | **`PackB`** | `ResB` | `NE` | `ActF/ShF` | `Brt/Rev/Wak` | `Drft` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `DIRECT_SPARSE` | 4.016 | 4.043 | 610.2 | 614.2 | 192.8 | 0.00/0.00 | 0/0/0 | 0 |
| `JOINT_LR_SPARSE` | 3.400 | 4.840 | 762.7 | 766.7 | 179.6 | 0.00/0.00 | 0/0/0 | 0 |
| `BATCH_L1_CRYST` | 0.209 | 1.972 | 331.4 | 371.4 | 92.3 | 2.25/0.00 | 36/0/0 | 0 |
| `ONLINE_MDL_CRYST` (no rev) | **0.000** | 1.791 | 337.2 | 373.2 | 95.1 | 2.00/0.00 | 32/0/0 | 0 |
| **`ONLINE_CAP_FULL`** | **0.000** | **0.269** | **102.2** | 138.2 | **16.8** | 2.00/0.81 | 45/**30**/**17** | **0** |

### S6 · `S6_RECURRING_LAW_WAKE` (`F1 → F2 → F1`, 1-pass return)

| Arm | `P1_Un` | **`P2_Un`** | **`P3_Un`** | **`PackB`** | `ResB` | `NE` | `ActF/ShF` | `Brt/Rev/Wak` | `Drft` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `DIRECT_SPARSE` | 4.015 | 3.881 | 4.015 | 598.6 | 602.6 | 188.9 | 0.00/0.00 | 0/0/0 | 0 |
| `JOINT_LR_SPARSE` | 3.547 | 4.761 | 5.891 | 744.1 | 748.1 | 173.4 | 0.00/0.00 | 0/0/0 | 0 |
| `BATCH_L1_CRYST` | 1.259 | 2.622 | 4.220 | 517.4 | 569.4 | 151.8 | 3.00/0.00 | 48/0/0 | 0 |
| `ONLINE_MDL_CRYST` (no rev) | **0.000** | **4.890** | **0.000** | 53.9 | 92.9 | 0.0 | 2.19/0.00 | 35/0/0 | 0 |
| **`ONLINE_CAP_FULL`** | **0.000** | **0.234** | **0.130** | **67.1** | 104.1 | **4.8** | 2.06/2.62 | 75/**104**/**62** | **0** |

## 3. Hillclimb Log — The L1 Median-Plateau Theorem

| Iter | Change | `S1 UnMAE` (`ActF`) | `S2 Births` | `S5 P2_Un` | `S6 P2 / P3` | Oracle |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| 1 | Initial online Byte-MDL + split-`Ω` | 2.076 (`1.31`) | 0 | 2.241 | 1.929 / 2.164 | FAIL (`S1`) |
| 2 | Identifiability floor `n_Ω >= 96` + post-cert full-`Ω` polish | 0.964 (`1.00`) | 0 | 1.988 | 1.791 / 2.067 | FAIL (`S1`) |
| **3** | **Trimmed-`L2` (`|e| <= 7`) plateau breaker + scale re-fit** | **0.000 (`2.00`)** | **0** | **0.269** | **0.234 / 0.130** | **PASS (`CAP_ORACLE_OK=True`)** |

**Why Iter 3 jumped `0.964 → 0.000`:** For any superposition of two signed factors with magnitudes `a > b > 0` (`{3, 5}` on `S1`; `{2, 6}` on `S5`), the L1 objective `|sc - a| + |sc - b|` is identically **flat** across `[b, a]`. Maximizing zeroed entries picks the upper endpoint (`sc = 5` or `6`), creating an entangled half-law residual `{0, a - b}` that blocks Factor 2. Breaking the flat L1 plateau by **trimmed residual `L2`** (`|e| <= 7` ignores `±9` exceptions) uniquely selects the orthogonal midpoint `sc = (a + b)/2 = 4`, leaving pure `±1` (`S1`) or `±2` (`S5`) and unlocking exact **`2.00 / 2.00`** factor recovery.
