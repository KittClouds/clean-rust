# `QUANTSUGI-A001` (`Q-KINTSUGI`) — Verified Experimental Results

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` · `quantsugi-a001`
- **Canonical Geometry:** `32 × 32` (`1,024` cells) × `16` `Z[i]` lanes (`Q_Wave_128 = 128 B`, `#align(64)`, `128 KiB` full-sheet L2 footprint; `Qk_Fano_Cell = 8 B`)
- **Compiler & Flags:** Odin `dev-2026-12-nightly:709b1cf` · `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -disallow-do -warnings-as-errors` (bounds ON)
- **Unit Tests:** `4 / 4` passed in `3.18 s` (`0` memory leaks)
- **Static Hygiene (`src/*.odin`):** `0` float types, `0` `do` keywords, `0` `/` or `%` operators in code
- **Dual-Pass Determinism (`run1 == run2`, volatile `*_us` stripped):** SHA-256 `219db105ae1fbe94433c5ee47deb9622b262787312673ae20a032c79da22a307`
- **Clean-Room Python 3 Oracle:** `QUANTSUGI_ORACLE_OK=True (7/7 core suites + GF16 d=5 + Z[i] Grover + Hygiene + Donors)`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`

---

## 1. Suite `QK-1` — Ambiguous-Hole Morphogenesis (Engine A vs. Live Classic `kintsugi`)

On the 2-hop locally ambiguous multi-track `32 × 32` bridge picture (where every hole rim cell has 2 locally compatible atlas states, so classic 1-step `certain()` stalls immediately):

| Test | Live Classic `kintsugi FILL` | Live Classic `kintsugi FIT` | **`Q-KINTSUGI` Engine A** |
| --- | :---: | :---: | :---: |
| Single 2-hop ambiguous bridges (`6` cases) | `0 / 6` (`STUCK`) | `0 / 6` (`STUCK`) | **`6 / 6` (`100%`, `24` total beats)** |
| All 6 bridges erased simultaneously (`12` cells) | `STUCK` | `STUCK` | **`WHOLE_CRYSTAL` (`1,024 / 1,024` exact)** |
| Wrong-cell corruption (`2 -> 9`) thaw & heal | — | — | **`true` (`1` Cryostasis thaw event)** |
| Frozen `kintsugi` `BOWL6` (`FOUND[3]`, `4×4` hole) | — | — | **`1,024 / 1,024` exact (`true`)** |

---

## 2. Suite `QK-2` — Schrödinger's Sheet (4-World Superposition → Single Distant Cue)

`4` distinct `32 × 32` worlds sharing an identical `8 × 8` central core (`64` cells) and unique single-cell world beacons at `(2, 2)`:

| Condition | Result | Crystal Cells | Superposed Cells | Exact Match |
| --- | --- | ---: | ---: | :---: |
| Seed ONLY shared `8 × 8` core (no cue) | **`OPEN_SUPERPOSED`** | `64` | `960` | Zero hallucinated collapses |
| Drop 1 cue cell at `(2, 2)` (`w = 0..3`) | **`WHOLE_CRYSTAL`** (`4 / 4`) | `1,024` | `0` | **`4 / 4` (`1,024/1,024`) in `69, 69, 73, 73` beats** |

---

## 3. Suite `QK-3` — Phase-Tagged Cauchy `GF(16)` `[7, 3, 5]` MDS vs. Live Classic `kintsugi-fano`

- **Exhaustive `GF(16)` MDS Proof (`4,096` codewords):** `min_d = 5`, `35 / 35` invertible triads (`0` collinear dead zones).
- **Identical-Delta Pair Head-to-Head (`200` families × `21` pairs = `4,200` cases):**
  - Live Classic `kintsugi-fano`: **`0 / 4,200` (`0.0%`)**
  - **`Q-KINTSUGI` Engine B**: **`4,200 / 4,200` (`100.0%`, max `1` round)**

### Hole-Size Sweep (Same `32 × 32` `SEAT[0..6]` Geometry)

| Hole (`w × h`) | Classic Lost Families | Classic Healed | `Q-KINTSUGI` Lost Families | `Q-KINTSUGI` Healed | Collinear Failures Eliminated |
| --- | ---: | :---: | ---: | :---: | ---: |
| `18×18 .. 21×21` | `0` | `true` | `0` | `true` | `0` |
| `22 × 21` | `16` | `false` | **`4`** | `false` | **`12` (`4×` reduction)** |
| `22 × 22` | `22` | `false` | **`8`** | `false` | **`14` (`2.75×` reduction)** |
| `23 × 23` | `171` | `false` | **`132`** | `false` | **`39`** |
| `24 × 24` | `320` | `false` | **`272`** | `false` | **`48`** |
| `25 × 25` | `454` | `false` | **`412`** | `false` | **`42`** |

### Wrong-Patch Sweep (`8` placements × `6` harms = `48` trials per square size)

| Patch Side | Classic Total (`48`) | `Q-KINTSUGI` Total (`48`) | `Q-KINTSUGI` Full-Cell (`SCRIBBLE/BLANK/STAMP/FOREIGN/SHIFTED`, `/40`) | `Q-KINTSUGI` `COLOURS_ONLY` (`/8`) |
| --- | ---: | ---: | :---: | :---: |
| `8 × 8` | `48` | **`48`** | `40 / 40` | `8 / 8` |
| `10 × 10` | `48` | **`48`** | `40 / 40` | `8 / 8` |
| `12 × 12` | `48` | **`48`** | `40 / 40` | `8 / 8` |
| `14 × 14` | `47` | `45` | `40 / 40` | `5 / 8` |
| `16 × 16` | `46` | `42` | `40 / 40` | `2 / 8` |
| `17 × 17` | `47` | `40` | `40 / 40` | `0 / 8` |
| `18 × 18` | `45` | `40` | `40 / 40` | `0 / 8` |
| `19 × 19` | `44` | `37` | `37 / 40` | `0 / 8` |
| `20 × 20` | `47` | `38` | `37 / 40` | `1 / 8` |
| `21 × 21` | `16` | `0` | `0 / 40` *(cliff)* | `0 / 8` |
| `22 × 22` | `0` | `0` | `0 / 40` | `0 / 8` |

---

## 4. Suite `QK-4` & `QK-5` — Cryostasis Bit-Exact Parity, Guards & Honest Economics

| Check | Measured Value |
| --- | --- |
| Engine A Cryostasis bit-exact parity (`4` worlds) | **`true`** (`0` bit-diff, `90,825` Cryostasis skips, `15,344` WHT ops) |
| Engine B Cryostasis bit-exact parity (`12×12` + id-pair) | **`true`** (`0` bit-diff) |
| Engine B `12×12 SCRIBBLE` Cryo vs. Eager | **`7,887 µs` vs. `19,584 µs` (`2.48×` faster, `902` skips)** |
| Engine B Identical-Delta Pair Cryo vs. Eager | **`566 µs` vs. `21,469 µs` (`37.9×` faster, `5,115` skips)** |
| Overflow (`> GROVER_AMP_CEIL`) / Zero-norm guard | **`true` / `true`** (fail-closed) |
| Weight-5 legal codeword forgery (`d = 5` MDS limit) | `WHOLE`, `matches_original = false` *(honest algebraic limit)* |
| `25 × 25` hole (`> 4` erasures in families) | **`OPEN_SUPERPOSED`** *(zero hallucination)* |
| `50 × 10×10 SCRIBBLE` CPU time (Classic XOR vs. `Q-KINTSUGI`) | `25,205 µs` vs. `370,309 µs` (`14.7×` cost for `GF(16)` MDS + `Z[i]`) |
| Sealed live `qst` chain receipt check | `epoch = 2`, `root = 0x243ffeb8b4631275` |
