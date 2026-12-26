# `HOLOTSUGI-AEGIS` (`holotsugi-aegis-a001`) — The Maxed-Out Absolute-Safest Holotsugi Engine

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `holotsugi-aegis-a001`
- **Crown Configuration:** **`1024 × 512` (`m = 10`, `n = 524,288` cells = `64 KiB`, `J = 36` Frobenius `Dyadic-T` checks/cell across `9` scales `s = 1..256`, `4,718,592` exact local parity laws)**
- **Live Read-Only Donors (zero reimplementation, zero edits):** `walshveil/src` (`wv.fwht_column`), `boundary/src` (`bnd.bnd_kerdock_build_gen`, `bnd.bnd_kerdock_coset_mask`, `bnd.bnd_walsh_mask`), `core:crypto/sha2` (pure integer stdlib SHA-256)
- **Frozen Predecessors (100% untouched):** `holotsugi/`, `holotsugi-qst/`, `holotsugi-scale/`, `boundary/`, `walshveil/`
- **Build & Hygiene:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds ON) · `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` · `3/3` unit tests in **`12.18 ms`** (`0` leaks)
- **Determinism & Oracle:** `run1 == run2` SHA-256 `47b0fa80766d75e299f2120c74c5003a68feb01807ec6d307d5e3e2e0d19848f` (`3,829 B`, `6.996 s` full 6-suite battery) · `final_receipt_root = 0x17105bfb504fc5a4` · **`AEGIS_ORACLE_OK=True passed=11/11 failed=[]`**
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`

---

## 1. Suite A — Verified `Dyadic-T` Scaling Ladder (`m = 3..10`)

| `m` | Sheet (`w × h`) | Cells `n` | Bytes | Scales | `J = 4(m-1)` | `wt(e_0)` | `2^{m-1} F_{m+1}` | Wrap Closure | Broken All Scales |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | ---: |
| `3` | `8 × 4` | `32` | `4 B` | `2` | `8` | `12` | `12` | `true` | `0` |
| `4` | `16 × 8` | `128` | `16 B` | `3` | `12` | `40` | `40` | `true` | `0` |
| `5` | `32 × 16` | `512` | `64 B` | `4` | `16` | `128` | `128` | `true` | `0` |
| `6` | `64 × 32` | `2,048` | `256 B` | `5` | `20` | `416` | `416` | `true` | `0` |
| `7` | `128 × 64` | `8,192` | `1 KiB` | `6` | `24` | `1,344` | `1,344` | `true` | `0` |
| `8` | `256 × 128` | `32,768` | `4 KiB` | `7` | `28` | `4,352` | `4,352` | `true` | `0` |
| `9` | `512 × 256` | `131,072` | `16 KiB` | `8` | `32` | `14,080` | `14,080` | `true` | `0` |
| **`10`** | **`1024 × 512`** | **`524,288`** | **`64 KiB`** | **`9`** | **`36`** | **`45,568`** | **`45,568`** | **`true`** | **`0`** |

---

## 2. Suite B & C — `1024 × 512` (`64 KiB`) Erasure & Adaptive Bit-Flipping Ceilings

### Random Erasures (`regrow_dyadic`, 9-scale bit-parallel peeling + `AEGIS_SEAL_96B` auth)
| Erasure % | Lost Cells (`n=524,288`) | Healed Bit-Exact | False Fills | Mean Beats |
| ---: | ---: | :---: | :---: | ---: |
| `85%` | `445,644` | `4 / 4` | `0` | `4.0` |
| `90%` | `471,859` | `4 / 4` | `0` | `6.0` |
| `92%` | `482,344` | `4 / 4` | `0` | `8.0` |
| `94%` | `492,830` | `4 / 4` | `0` | `15.0` |
| **`95%`** | **`498,073`** | **`4 / 4`** | **`0`** | **`33.0`** |
| `96%` | `503,316` | `0 / 4` *(cliff)* | `0` | `11.2` |

### Simultaneous Random Bit-Flips (`mend_grad_dyadic`, adaptive graduated `24/36 → 19/36` SWAR bit-flipping)
| Flip % | Flipped Cells | `RAW_1024` OK / Miscorr | `AEGIS_SEAL_96B` OK / Miscorr / Refused | Mean Iters |
| ---: | ---: | :---: | :---: | ---: |
| `28%` | `146,800` | `4/4` / `0` | `4/4` / `0` / `0` | `16.0` |
| `30%` | `157,286` | `4/4` / `0` | `4/4` / `0` / `0` | `20.5` |
| `32%` | `167,772` | `4/4` / `0` | `4/4` / `0` / `0` | `23.5` |
| `34%` | `178,257` | `4/4` / `0` | `4/4` / `0` / `0` | `31.5` |
| **`35%`** | **`183,500`** | **`4/4` / `0`** | **`4/4` / `0` / `0`** | **`51.0`** |
| `36%` | `188,743` | `0/4` / `0` | `0/4` / `0` / `4` | `72.0` |
| `40%` | `209,715` | `0/4` / `0` | `0/4` / `0` / `4` | `72.0` |
| `45%` | `235,929` | `0/4` / `0` | `0/4` / `0` / `4` | `72.0` |

Adaptive graduated bit-flipping lifted local integer bit-flip healing on `1024 × 512` from `28.0%` (fixed majority) to **`35.0%` (`183,500` simultaneous flips = `+7.0 pp`)** with **`0` silent miscorrections**.

---

## 3. Suite D — Simultaneous Mixed Damage (`mend_mixed_dyadic`, Erased Cells Abstain!)
| Erasures % | Bit-Flips % | Healed Bit-Exact + Auth | Silent Miscorrections | Mean Iters |
| ---: | ---: | :---: | :---: | ---: |
| `20%` (`104,857`) | `15%` (`78,643`) | **`4 / 4`** | **`0`** | `6.0` |
| `30%` (`157,286`) | `15%` (`78,643`) | **`4 / 4`** | **`0`** | `18.3` |
| `40%` (`209,715`) | `10%` (`52,428`) | **`4 / 4`** | **`0`** | `51.3` |

---

## 4. Adversarial `45,568`-Bit Legal Codeword Swap & Extreme-Safety Modes (`PLOTKIN_50_RM10` & `KERDOCK_20`)
- **Adversarial `45,568`-bit legal Rule-150 codeword swap (`broken == 0`):**
  - `RAW_1024`: fooled `8/8` *(honest proof that a raw unauthenticated linear code cannot detect a legal codeword swap)*
  - **`AEGIS_SEAL_96B` (`96 B` payload + `256`-bit `SHA-256`):** **`8/8 (100%)` caught & refused (`.REFUSED_TAMPERED`)**
  - **`KERDOCK_20` (live `boundary/src` `Kerdock K(10)`):** **`8/8 (100%)` caught & refused (`.REFUSED_TAMPERED`)**
- **`PLOTKIN_50_RM10` (`11` bits = `0..2,047`, exact algebraic theorem verified exhaustively over ALL `2,047` nonzero codewords!):**
  - **`min_d = 262,144` (`50.00%` EXACT Plotkin ceiling!)**, `max_w = 524,288`, `exact_half_cnt = 2,046 / 2,046`
  - `45%` random flips (`235,929` wrong cells): **`4/4 (100%)`** recovered via Stage 2 exact full-sheet ML!
  - `47%` random flips (`246,415` wrong cells — `3%` shy of coin-flip static!): **`4/4 (100%)`** recovered!
  - **Worst-case `131,071`-bit adversarial push toward nearest rival:** **`4/4 (100%)` `.CERTIFIED_UNIQUE`**!
- **`KERDOCK_20` (`20` bits = `1,048,576` states, live `boundary/src` + live `walshveil/src` 512-coset FWHT):**
  - `33%` random flips (`173,015` wrong cells): **`4/4 (100%)` `.CERTIFIED_AUTHENTIC`**!
  - `40%` random flips (`209,715` wrong cells, Stage 2 Row-0 `512`-coset FWHT + full-sheet verify): **`3/4` recovered, `1/4` cleanly refused `.REFUSED_AMBIGUOUS`, `0` silent miscorrections**!
