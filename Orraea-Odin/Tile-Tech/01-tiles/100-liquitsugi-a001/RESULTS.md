# `LIQUITSUGI-A001` (`L-KINTSUGI` · Tile `#100`) — Verified Experimental Results

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` · `liquitsugi-a001` (Tile `#100`)
- **Canvas & Receipt Footprint:** `32 × 32` (`1,024` cells), `Lk_Receipt_64 = 64 B` (`#align(64)`), `Lk_Canvas = 470,016 B` (includes 8-slot Shelter Bank + 128-entry snapshot journal)
- **Live Read-Only Donors (5 frozen trees SHA-256 verified unchanged):** `liquid_transducer-a003/src`, `paladin/src`, `quantsugi-a001/src`, `quantsugi-a002/src`, `kintsugi-fano/src`
- **Tests & Hygiene:** `2 / 2` `odin test` passed in `8.84 ms` (`0` leaks, bounds ON, `-vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -vet-packages:liquitsugi -warnings-as-errors`); static hygiene `0` float/`do`/`/`/`%` in `src/*.odin`
- **Dual-Pass Determinism (`run1 == run2`, volatile `*_us` stripped):** SHA-256 `c888eb8bbef277f201acf0281a85d4d39ef6c2e5306952b21614daa536b58fbb`
- **Independent Python 3 Oracle:** `LIQUITSUGI_ORACLE_OK=True (6/6 suites + Hygiene + 5 Frozen Donors + GF16 Delta Linearity)`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`

---

## 1. Suite `LK-1` — The Paint-vs.-Damage Paradox

| Phase / Attack | Measured Outcome |
| --- | --- |
| `1,000` transient random observation glitches | **`0` local melts, `0` whole-sheet melts** (`1,024/1,024` `.CRYSTAL` intact) |
| Physical RAM damage (`10×10 SCRIBBLE`, `18×18 COLOURS_ONLY`, `21×21 HOLE`, identical-delta pair) | **`4 / 4` (`100%`) healed** via live `quantsugi-a002` (`0` melts) |
| Persistent `4 × 4` handle edit (`16` cells) | **`16` `.GOLD_SEAM`, `1,008` `.CRYSTAL`, `0` whole melts** in **`196 µs`**; `1,024/1,024` exact match; `qk_fano_sound = true` |
| Ancestor custody | Intact original Picture `A` preserved immutably in **Shelter Slot `0`** (`true`) |
| Post-edit `12 × 12 SCRIBBLE` directly over new `4 × 4` handle | **`true` — healed `1,024 / 1,024` TO the new gold-seamed picture** (NOT erased back to `A`!) |

---

## 2. Suite `LK-2` — Multi-Shape Lifecycle, `VERNALIS_WAKE` & Quarantine (`A → B → C → A → B → A'`)

| Transition | Ticks Used | `VERNALIS_WAKE` | Exact Match (`1,024/1,024`) | Notes |
| --- | ---: | :---: | :---: | --- |
| `A → B` (new world, from scratch) | `2,138` | `false` | `true` | Shelters `A` (Slot `0`) |
| `B → C` (new world, from scratch) | `2,138` | `false` | `true` | Shelters `B` (Slot `1`) |
| `C → A` (returning world) | **`64`** | **`true`** | **`true`** | **`33.4×` faster** than from-scratch (`32` melt + `32` probe) |
| `A → B` (returning world) | **`64`** | **`true`** | **`true`** | **`33.4×` faster** than from-scratch |
| `B → A'` (`A` + new `4 × 4` handle) | **`224`** | **`true`** | **`true`** | **`2` probed handle cells `.QUARANTINED` on wake**, `16` welded to `.GOLD_SEAM` (`9.5×` faster than from-scratch!) |

---

## 3. Suite `LK-3` — Observation Noise Sweep (`0% .. 25%`, `2,000` Ticks + Real `2 × 2` Edit)

| Noise % | False Local Melts | False Whole Melts | Adapted `mu_q8` | Adapted `melt_bar` | Intact Before Edit | Real `2 × 2` Edit Welded (`/4`) |
| ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| `0%` | `0` | `0` | `12` | `4` | `true` | **`4 / 4`** |
| `5%` | `0` | `0` | `13` | `4` | `true` | **`4 / 4`** |
| `10%` | `0` | `0` | `18` | `4` | `true` | **`4 / 4`** |
| `15%` | `0` | `0` | `16` *(clamped)* | `4` | `true` | **`4 / 4`** |
| `20%` | `0` | `0` | `16` *(clamped)* | `4` | `true` | **`4 / 4`** |
| `25%` | `0` | `0` | `16` *(clamped)* | `4` | `true` | **`4 / 4`** |

---

## 4. Suite `LK-4` & `LK-5` — Live `PALADIN` `E_8(16)` Armor, Cold-Start Restore & Shelter Exhaustion

| Check | Measured Value |
| --- | --- |
| Live `PALADIN` `E_8(16)` (`lst.lst_armor`): clean / 1-lane / 2-lane | `LATTICE_CLEAN` / **`true` (`LATTICE_REPAIRED`)** / **`true` (`LATTICE_REPAIRED`)** |
| Live `PALADIN` `E_8(16)` illegal `(+16, +16)` lattice displacement | **`true` (`LATTICE_REJECTED`, fail-closed)** |
| Sealed journal cold-start restore (`45` entries, root `0x2dc51a9cef75c9b9`) | **`cold_restore_ok = true`**, `3` slots restored, `0` dropped |
| `1`-bit tampered journal rejection | **`tampered_journal_rejected = true`** |
| Live `VERNALIS_WAKE` of `A, B, C` after cold-start restore | **`[true, true, true]`** |
| Shelter exhaustion (`9` distinct worlds > `LK_SLOTS = 8`) | `shelter_len = 8`, `shelter_full_hits = 1`, `LK_FLAG_SHELTER_FULL = true`, **Slots `0..7` untouched (`true`)** |
