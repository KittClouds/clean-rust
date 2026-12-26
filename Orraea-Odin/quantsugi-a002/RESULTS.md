# `QUANTSUGI-A002` — Verified Experimental Results

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` · `quantsugi-a002` (inherits frozen `quantsugi-a001` `098` directly, zero edits to any donor)
- **Live Read-Only Donors (5 trees SHA-256 verified unchanged):** `quantsugi-a001/src`, `walshveil/src`, `qst/src`, `kintsugi/src`, `kintsugi-fano/src`
- **Compiler & Flags:** Odin `dev-2026-12-nightly:709b1cf` · `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -disallow-do -warnings-as-errors` (bounds ON)
- **Tests:** `4/4` `quantsugi-a001` regression (`3.22 s`) + `3/3` `quantsugi-a002` unit tests (`1.00 s`, `0` leaks)
- **Static Hygiene (`src/*.odin`):** `0` float types, `0` `do`, `0` `/` or `%` in code
- **Dual-Pass Determinism (`run1 == run2`, volatile `*_us` stripped):** SHA-256 `5282d7363de3ac08d0d51e2fc9db44490f86814365488ce8f6bda5d2378c83af`
- **Clean-Room Python 3 Oracle:** `QUANTSUGI_A002_ORACLE_OK=True (5/5 suites + Hygiene + 5 Frozen Donors + Coset Graph LB>=4)`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`

---

## 1. Suite `A2-1` — Live `walshveil` `CHROMATIC` Morphogenetic Blueprint Compiler (Engine A)

Compiled raw 3-colour `kintsugi` `BOWL_FRAMED` (`178` cells) and `CUP_FRAMED` directly into `<= 15`-state `Q-KINTSUGI` `Z[i]` blueprints using live `wv.graph_color(.DSATUR)` + `wv.color_recolor` + `wv.schedule_from_coloring` (zero random `hunt` search):

| Motif | Cells | States | Clique Lower Bound | Clashes | Walsh Schedule | Compile Time | Raw `4×4 / 6×6 / 8×8` Matched | **`walshveil` Compiled Matched (Beats)** |
| --- | ---: | ---: | ---: | ---: | :---: | ---: | :---: | :---: |
| `BOWL_FRAMED` | `178` | **`10`** | **`10` (proven optimal)** | `0` | `CERTIFIED_EXACT` (`rank=4`) | `751 µs` | `[1011, 992, 974]` | **`[1024, 1024, 1024]` (`[4, 6, 7]` beats)** |
| `CUP_FRAMED` | `56` | **`10`** | — | `0` | `CERTIFIED_EXACT` | — | — | **`1024 / 1024`** (`4×4` hole exact) |

---

## 2. Suite `A2-2` — Live `walshveil` `CHROMATIC` Zero-Conflict Fano-MDS Schedule (Engine B)

- `256`-family parity coset (`== wv.MAX_BLOCKS`): **`8` colours** (`clique_lower = 4`, `0` clashes, `wv.schedule_from_coloring = CERTIFIED_EXACT`, `log_m = 3`, `rank = 3`).
- Full `32 × 32` torus (`1,024` families): **`32` independent color classes**, **`0` intra-class cell collisions** across all `1,024` families (100% race-free parallelizable).

---

## 3. Suite `A2-3` — `COLOURS_ONLY` Sweep (`8 × 8` .. `32 × 32`, `8` Trials Each)

| Patch Side | Live Classic `kintsugi-fano` | Frozen `quantsugi-a001` | **`QUANTSUGI-A002`** | `a002` Member Erases | `a002` Whole-Cell Erases |
| --- | :---: | :---: | :---: | ---: | ---: |
| `8 × 8` | `8 / 8` | `8 / 8` | **`8 / 8`** | `1,524` | `0` |
| `12 × 12` | `8 / 8` | `8 / 8` | **`8 / 8`** | `3,433` | `0` |
| `16 × 16` | `7 / 8` | `3 / 8` | **`8 / 8`** | `6,123` | `0` |
| `17 × 17` | `5 / 8` | `1 / 8` | **`8 / 8`** | `6,909` | `0` |
| `18 × 18` | `4 / 8` | `1 / 8` | **`8 / 8`** | `7,745` | `0` |
| **`20 × 20`** | `1 / 8` | `0 / 8` | **`8 / 8`** | `9,561` | **`0`** |
| `24 × 24` | `0 / 8` | `0 / 8` | **`1 / 8`** | `13,748` | `0` |
| `28 × 28` | `0 / 8` | `0 / 8` | `0 / 8` *(cliff)* | `171` | `4,810` |
| `32 × 32` | `0 / 8` | `0 / 8` | `0 / 8` *(cliff)* | `0` | `7,754` |

---

## 4. Suite `A2-4` — Full 6-Harm Wrong-Patch Sweep (`8 × 8` .. `22 × 22`, `48` Trials / Size)

| Patch Side | Live Classic (`48`) | Frozen `a001` (`48`) | **`QUANTSUGI-A002` (`48`)** | `a002` Breakdown (`SCR/BLK/STM/FOR/SHF/COL`) |
| --- | ---: | ---: | ---: | --- |
| `8 × 8` | `48` | `48` | **`48`** | `8 / 8 / 8 / 8 / 8 / 8` |
| `10 × 10` | `48` | `48` | **`48`** | `8 / 8 / 8 / 8 / 8 / 8` |
| `12 × 12` | `48` | `48` | **`48`** | `8 / 8 / 8 / 8 / 8 / 8` |
| `14 × 14` | `47` | `45` | **`48`** | `8 / 8 / 8 / 8 / 8 / 8` |
| `16 × 16` | `46` | `42` | **`48`** | `8 / 8 / 8 / 8 / 8 / 8` |
| `17 × 17` | `47` | `40` | **`48`** | `8 / 8 / 8 / 8 / 8 / 8` |
| `18 × 18` | `45` | `40` | **`48`** | `8 / 8 / 8 / 8 / 8 / 8` |
| `19 × 19` | `44` | `37` | **`48`** | `8 / 8 / 8 / 8 / 8 / 8` |
| **`20 × 20`** | `47` | `38` | **`48`** | **`8 / 8 / 8 / 8 / 8 / 8`** |
| **Subtotal `8..20`** | **`413 / 432`** | **`386 / 432`** | **`432 / 432` (`100.0%`)** | **Perfect across all 6 harm types** |
| `21 × 21` | `16` | `0` | `8` | `0 / 0 / 0 / 0 / 0 / 8` |
| `22 × 22` | `0` | `0` | **`8`** | `0 / 0 / 0 / 0 / 0 / 8` |

---

## 5. Suite `A2-5` — Identical-Delta, Cryostasis Parity, Ablation & Economics

| Check | Measured Value |
| --- | --- |
| Identical-delta pairs (`200 × 21 = 4,200`) | **`4,200 / 4,200` (`100.0%`, max `1` round)** |
| Cryostasis bit-exact parity (`18×18 SCRIBBLE` + id-pair) | **`true`** (`0` bit-diff) |
| Identical-delta Cryo vs. Eager timing | **`379 µs` vs. `7,822 µs` (`20.6×` faster, `3,069` skips)** |
| `18×18 SCRIBBLE` Chromatic vs. Linear rounds | `1` vs. `1` (both exact; Chromatic adds `0`-collision lock-free classes) |
| `50 × 10×10 SCRIBBLE` CPU time (Classic / `a001` / `a002`) | `23.5 ms` / `360.7 ms` / **`304.8 ms` (`1.18×` faster than `a001`, `13.0×` vs. raw XOR)** |
| Weight-5 codeword forgery (`d = 5` limit) / `25×25` hole | `WHOLE` (`matches_original = false`) / **`OPEN_SUPERPOSED`** |
| Sealed live `qst` chain receipt | `epoch = 8`, `root = 0xedb759513f1f611f` |
