# `PHANTOMWING-A003` (V3.1 · Hillclimbed) · Results Summary

- **Binary:** `C:\orraea-odin-target\phantomwing-a003\phantomwing_a003.exe` (`640,000 B`, SHA-256 `f2310fbce32184272020ee1a5f28a9cb0c2cbe1fdb4f00dadaf7d2709f98942f`)
- **Dual-Run Determinism (`RUN-01 == RUN-02`, `1,057.95 ms`):**
  - `origin_root`: `0x757137fc058acd50`
  - `PW-A003-RECEIPT.json`: SHA-256 `d78609f453af6eeaa88e2629a228ad91572c731bc5303767da1220e056aa13a1`
  - `PW-A003-5WIRE.csv`: SHA-256 `2355b60919ec00df1df0d33762cb3236de35a40b61cccea24e89d5ea23052e05`
  - `PW-A003-6WIRE.csv`: SHA-256 `b9699889600aa6842302a7b5386467ba8aa243b0106125ddca55e4044d51be51`
- **Oracle Status:** **`24/24` PASS (`all_ok: true`)**, `10/10` frozen `phantomwing/` + `a002` custody verified unchanged.

## 1. Hillclimb Progression: `a001/v2` → `a002` → `a003`

### 5-Wire Compiler (`512` worlds × `8` held-out bits = `4,096`)
| Task | Frozen `a001` Exact (Bill) | `a002` Exact (Bill) | **`a003` Exact (Bill)** | `a003` Held-Out Hits |
|---|---:|---:|---:|---:|
| `pair` | 443 (`838`) | 512 (`156`) | **512 (`156`)** | **4,096/4,096 (100.0%)** |
| `mux` | 405 (`843`) | 512 (`156`) | **512 (`156`)** | **4,096/4,096 (100.0%)** |
| `mixed` | 500 (`1,252`) | 457 (`366`) | **496 (`383`)** | **4,038/4,096 (98.6%)** |
| `sealed_maj3_gated` | 0 (`1,418`) | 213 (`446`) | **418 (`337`)** | **3,868/4,096 (94.4%)** |
| `sealed_mux_or` | 1 (`2,441`) | 453 (`445`) | **469 (`572`)** | **3,976/4,096 (97.1%)** |
| `sealed_chain_xor` | 0 (`1,251`) | 291 (`270`) | **267 (`389`)** | **3,577/4,096 (87.3%)** |
| `sealed_perm_dual` | 379 (`1,299`) | 402 (`401`) | **407 (`408`)** | **3,866/4,096 (94.4%)** |
| `sealed_neg_parity` | 445 (`1,593`) | 438 (`935`) | **496 (`1,215`)** | **4,035/4,096 (98.5%)** |

### 6-Wire Compiler & Ghost Gate (`256` worlds × `16` held-out bits = `4,096`)
| Task | `v2` Exact (Bill) | `a002` Exact (Bill) | **`a003` Exact (Bill)** | `v2` Naive Ghost | **`a003` Ghost** |
|---|---:|---:|---:|---:|---:|
| `w6_xor_peel` (bent!) | 0 (`10,531`) | 256 (`392`) | **256 (`392`)** | 193 (75.4% FP!) | **0 (0.0%)** |
| `w6_mux_comp` | 0 (`11,245`) | 170 (`4,389`) | **244 (`2,615`)** | 0 | **0** |
| `w6_maj3_mux` | 231 (`3,370`) | 255 (`2,494`) | **255 (`1,492`)** | 0 | **0** |
| `w6_neg_guard` | 249 (`1,452`) | 248 (`1,199`) | **246 (`820`)** | 0 | **0** |
| `w6_deep_and` | 174 (`2,758`) | 171 (`2,698`) | **241 (`778`)** | 0 | **0** |
| `w6_random` (noise) | 0 (`11,250`) | 0 (`3,425`) | **0 (`2,093`)** | 19 (7.4%) | **228 (89.1%)** |

## 2. Crucibles `C3`–`C7`
- **`C3` Active SPRT Witness:** `0` false promos on `shared_source`, `closed`, AND **`noisy_10` (`13 → 0`)**; `independent` FP cut `21 → 12` (see `NEGATIVE-RESULTS.md` for abstention trade-off).
- **`C4` Autonomous Wake-Sleep Macro Forge:** **`64/64` (`100.0%`)** autonomous discovery of hidden `MUX(a,b,c)` (zero hard-coded macro!), lifting downstream exact recovery **`0/512 → 361/512` (`70.51%`)**, null control **`64/64 → 64/64`**.
- **`C5` Adaptive-Horizon Archive:** `d3_abrupt`: `a001_ut = 9,726 → a003 = 11,915` (`+2,189`); still beats `recency` on `d5_drift16` (`6,827` vs `6,501`) and `d8_drift16` (`4,640` vs `4,586`).
- **`C6` Phase-Flip, Lag-Tap & Two-Stage Wide-32 Retina:**
  - `W3_PHASE_FLIP`: cumulative `4,289/8,192 (52.4%)` → `a002` `4,557 (55.6%)` → **`a003` `7,560/8,192 (92.29%)`**.
  - `W1_TIME_GHOST`: cumulative `4,097/8,192 (50.0%)` → **`a003` `7,703/8,192 (94.03%)`**.
  - Wide-32 Support (`28` distractors): `a002` `68/128` → **`a003` `128/128 (100.00%)`**; `wide32_mux` `3,194 →` **`4,096/4,096 (100.00%)`**; `wide32_bent` **`4,096/4,096 (100.00%)`**.
- **`C7` Brand-New Unseen Stress Crucibles (Never Seen by `a001`/`v2`/`a002`):**
  - `u6_neg2_and` (`(~(e&f)) & ((a^b)|(c&d))`): `beam 0/128` → **`a003` `128/128` EXACT (`2,048/2,048 = 100.00%`)**.
  - `u6_xor_mux_deep` (`(f&((a&b)^(c&d)))|(~f&((a|e)&(b^d)))`): `beam 0/128` → **`a003` `121/128` EXACT (`2,012/2,048 = 98.24%`)**.
  - `u6_bent_noisy1` (1-bit poisoned bent): `beam 0/128` → **`a003` `126/128` EXACT (`2,034/2,048 = 99.32%`)**.
  - `u6_wide64_bent` (`D=64`, `60` distractors): **`60/64` exact support**, **`4,031/4,096 (98.41%)`** held-out hits.
