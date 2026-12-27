# Palindromia-A002 — Confirmation Results (V1 vs V2 vs V3)

**Campaign:** `palindromia-v2v3-v01` · **Attempt:** `palindromia-a002`  
**Disposition:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Deterministic Artifact:** `C:\orraea-odin-target\palindromia-a002\palindromia_a002_run1.json` == `run2.json`  
**Dual-Run SHA-256:** `ff0ef157b7c2d9d6d64d7796132f09d0cf8e50433196ea382846a39bbd992009` (`0.087–0.092 s` per confirmation run)  
**Odin Unit Tests:** `8/8 PASS` (`7.37 ms`, `0` memory leaks)  
**Source Hygiene (`src/*.odin`):** `files=7`, `float_hits=0`, `do_hits=0`, `alloc_hits=0`  
**Frozen V1 Custody (`Orraea-Odin/palindromia/src`):** `6/6` exact SHA-256 match  
**Python Math Witnesses:** `lin2x2_bijection_linear = 16/16 & 256/256`, `frobenius_16x16_t32 = True`

---

## 1. ABI & Footprint Comparison

| Structure / Asset | V1 (`palindromia`) | V2 / V3 (`palindromia-a002`) | Ratio / Notes |
| --- | ---: | ---: | --- |
| `16×16` grid state (`Planes`) | `32 B` | `32 B` (imported from V1) | Identical |
| `32×32` grid state (`Planes32`) | N/A | `128 B` (`[4][4]u64`) | 1:1 aligned with `QUANTSUGI-A003` / `LIQUITSUGI-A003` |
| `16×16` spacetime breadcrumb | `32 B/tick` (full snapshot) | `6 B/tick` (`Breadcrumb6`) | `5.33×` smaller than full state |
| `32×32` spacetime breadcrumb | N/A | `12 B/tick` (`Breadcrumb12_32`) | `10.67×` smaller than `128 B` full state |
| `[256, 14]` codec table | `411,840 B` (`402.2 KiB` codebook) | `448 B` (`Lin_Basis14` `14×32 B`) | **`919.3×` smaller** |
| Authenticated origin space | `12,870` unauthenticated words (`VAULT_4X4`) | `4,294,967,296` (`2^32`) authenticated words (`VAULT_8X8`) | `333,719×` larger + 32-bit keyed Feistel MAC |

---

## 2. Seven-Crucible Confirmation Scoreboard

### Crucible 1 · Keyed Bijective Physics & Authenticated `8×8` Origin Vault
| Metric | Frozen V1 (`FEISTEL2X2`) | V2 (`FEISTEL2X2_KEYED` + Auth `8×8` Vault) |
| --- | ---: | ---: |
| Valid codeword roundtrip | `500 / 500` | **`500 / 500`** |
| Valid-codeword swap attack caught | `0 / 500` (`500/500` fooled) | **`500 / 500`** (`100.0%` caught) |
| Wrong-key rejection (1-bit key flip) | N/A | **`500 / 500`** (`100.0%` caught) |
| 512-tick keyed exact reversibility | N/A | **`500 / 500`** (`100.0%` bit-exact) |

### Crucible 2 · `16×16` Mid-Flight Spacetime Fault Surgery (`6 B/tick`, `T = 16`)
| Fault Regime (`256` trials each) | Mean Avalanche at `T=16` | Max Avalanche | V1 (`r = 40`) Exceeded | V2 Spacetime Surgery Exact Origin & Clean End |
| --- | ---: | ---: | ---: | ---: |
| 1-bit mid-flight cosmic ray | `80.86` bits | `147` bits | `177 / 256` (`69.1%`) | **`256 / 256` (`100.0%`)** |
| 2-bit simultaneous mid-flight cosmic ray | `89.54` bits | `145` bits | — | **`256 / 256` (`100.0%`)** (`11/256` via 1-bit single-step collapse) |
| 3-bit simultaneous cosmic ray (honest boundary) | — | — | — | **`0 / 256`** (outside 2-bit design envelope; cleanly refused) |

### Crucible 3 · Light-Cone Factorized Retrodiction (`MAX_ERASED_V2 = 64`)
| Regime (`64` trials each) | Frozen V1 (`MAX_ERASED = 14`) | V2 (`pal_retrodict_lightcone`) | Comparison |
| --- | --- | --- | --- |
| `n = 12` random erasures (`BBM`, `T = 4`, single merged cone) | `64 / 64` solved (`mean_cost = 398.9`) | `64 / 64` **exact fiber & origin match** (`mean_cost = 16,388.0`) | Exact parity; V1 Gosper mass-slice wins when cones merge (see [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/NEGATIVE-RESULTS.md)) |
| `n = 24` erasures (4 disjoint `2×3` patches, `FEISTEL2X2`, `T = 2`) | **`64 / 64` REFUSED** (`FLAG_NOT_ENUMERATED`) | **`64 / 64` SOLVED** (`mean_cost = 514.0` evals) | **`~65,281×` fewer evals** than $2^{24}\cdot 2 = 33,554,432$ brute force |

### Crucible 4 · Strictly $\mathbb{F}_2$-Linear Bijection (`LIN2X2`) + `448 B` Evolved Extended-BCH `[256, 14]`
| Horizon | Exact `d_min` (all `16,383` non-zero words) | Certified Radius `r` | Full-Radius Repair (`128` trials) | Storage |
| --- | ---: | ---: | ---: | ---: |
| V1 `FEISTEL2X2` @ `T = 16` | `82` | `40` | V1 baseline | `411,840 B` (`402.2 KiB`) |
| **V2 `LIN2X2` @ `T = 16`** | **`96`** (`+14`) | **`47`** (`+7`) | **`128 / 128` (`100.0%`)** | **`448 B`** (`919.3×` smaller) |
| **V2 `LIN2X2` @ `T = 24`** | **`100`** (`+18`) | **`49`** (`+9`) | **`128 / 128` (`100.0%`)** | **`448 B`** (`919.3×` smaller) |
| **V2 `LIN2X2` @ `T = 32`** | **Frobenius identity (`E^32 = I`)** | — | Confirmed `frobenius_t32_identity = true` | Algebraic boundary documented |

### Crucible 5 · V3 Native `32×32` (`1,024`-Cell) Bit-Parallel Margolus Engine
| Check | Measured Result |
| --- | --- |
| Bit-parallel vs independent `32×32` scalar oracle (all 6 rules, 16 steps each) | **`0 / 768` mismatches** |
| 1,000-tick exact forward/reverse identity (all 6 rules × 8 random states) | **`48 / 48` (`100.0%`)** |
| `32×32` `12 B/tick` spacetime surgery — 1-bit mid-flight cosmic rays | **`128 / 128` (`100.0%`)** |
| `32×32` `12 B/tick` spacetime surgery — 2-bit mid-flight cosmic rays | **`128 / 128` (`100.0%`)** (mean avalanche `241.00` bits, max **`544` bits**) |

### Crucible 6 · V3 Sparse-Block Counterfactual Light-Cone Patching (`32×32`, 6 rules × 4 trials = 24/horizon)
| Horizon | Bit-Exact Match vs Full Re-Sim | Mean `2×2` Blocks Evaluated | Full Grid Blocks (`256·T`) | Compute Saved |
| --- | ---: | ---: | ---: | ---: |
| `T = 2` | **`24 / 24`** | `13.00` | `512` | **`97.46%`** |
| `T = 4` | **`24 / 24`** | `126.00` | `1,024` | **`87.70%`** |
| `T = 6` | **`24 / 24`** | `451.00` | `1,536` | **`70.64%`** |
| `T = 8` | **`24 / 24`** | `1,100.00` | `2,048` | **`46.29%`** |

### Crucible 7 · V3 Self-Healing Quad-BBM Reversible Computer & 128-Tick Rolling Survival
| Benchmark | Unhealed Raw Run | V3 Self-Healed Result | Trace Overhead |
| --- | --- | --- | --- |
| 4-gate 12-rail parallel `BBM` under 1-bit/2-bit mid-flight cosmic rays (`T = 6`) | `256 / 256` corrupted (`0%` clean) | **`256 / 256` exact 12-rail truth tables + exact `t=0` rewind** | `84 B` (`7 × 12 B`) |
| 128-tick rolling checkpointed `FEISTEL2X2_KEYED` (`8` windows × `16` ticks, 1 ray/window × `64` runs) | Avalanches up to `493` bits/window | **`64 / 64` runs exact (`512 / 512` sequential cosmic rays healed)** | `204 B/window` (`17 × 12 B`) |

---

## 3. Frozen V1 Predecessor Custody Hashes (`Orraea-Odin/palindromia/src/`)

| File | Verified SHA-256 |
| --- | --- |
| `pal_codec.odin` | `4a17428b874adf0c304083dd297ee8a3115cbe30ec3a7d6a694b721c10fa9593` |
| `pal_engine.odin` | `cabdb876c246abe9f8de6283e5122e350a8c9ff5e65c143d2123ea36a0762d46` |
| `pal_logic.odin` | `53f22966c13d30642b1baa124374a4c51af76d627b9e46a9ca438db7b7000a37` |
| `pal_retrodict.odin` | `cd2357fd371b1a3ae189ae4bfc1563c9d5eb25fed87f06b11ca304b782d9409e` |
| `pal_store.odin` | `3c399b2eb06396fa1bf41e26bcc811cedefa554174b8a2db711e5fb0fd6c362e` |
| `pal_types.odin` | `6254f2dc3674217fdc19d2ed4e15ec874379e0e02fb16ab929434f163f3de7c0` |
