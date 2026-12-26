# `symbio-fano-tsugi-a001` · The Living Tissue Kitchen-Sink Crucible · Results Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run:** `symbio-fano-tsugi-a001`  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Toolchain:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds checks ON)  
**Static hygiene (`src/*.odin`):** `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`  
**Unit tests:** `1/1` passed in `1.4494ms` (`0` warm heap allocations, `0` leaks, `0` bad frees; verified live `HOLOTSUGI`, `KINTSUGI-FANO`, `PALINDROMIA`, `TUBULINA-V2`, `Axon_Live_Bus`, and `Axon_Event_64` CRC32)  
**Determinism:** `run1 == run2` [sft_raw.json](file:///C:/orraea-odin-target/symbio-fano-tsugi-a001/run1/sft_raw.json) (`6,933 B`, SHA-256 `4502baa1a5dd38c67c21c27f833eeabb9a55bb23a974c5a09b36d093c5d4f310`)  
**Final receipt root:** `0xce8944789fe61e12`  
**Oracle:** `SFT_ORACLE_OK=True` (`5/5`, `failed=[]`)  
**Live read-only Tile-Tech donors (13 frozen packages, zero edits):** `cap-frozen`, `walshveil`, `yggdrasil`, `holo`, `credit`, `qst-v3`, `homeostasis`, `spider-vs-serpent-a001`, `dendrite_axon`, `axon_tile`, `tubulina`, `tubulina-v2`, `holotsugi`, `kintsugi-fano`, `palindromia`.

## Act I · Settling the `#1` & `#2` Champion Quartet Mystery (`4! = 24` Serpent Orders vs Invariant Spider, `H1..H5`, `8` seeds)

| Quartet | SPIDER MAE (`inv`) | Best SERPENT Order (MAE) | Worst SERPENT Order (MAE) | Serpent Beats Spider |
| --- | :---: | --- | --- | :---: |
| `CAP+WAL+YGG+HOL` | `2.3840` (`true`) | **`WAL → CAP → YGG → HOL` (`2.3573`)** | `HOL → CAP → YGG → WAL` (`2.5213`) | `3 / 24` |
| `CAP+WAL+HOL+CRD` | `2.5293` (`true`) | **`WAL → CRD → CAP → HOL` (`2.4535`)** | `HOL → CAP → CRD → WAL` (`2.6387`) | `7 / 24` |

- Spider beats `21/24` and `17/24` Serpent orderings, **yet** putting fast spectral `WAL` at slot `A` and associative `HOL` at slot `D` lets Serpent take the new lowest pooled MAE (`2.3573` and `2.4535`). Reversing them (`HOL` at `A`, `WAL` at `D`) is the single worst Serpent order on both quartets.

## Act II · `N = 7` Living Tissue Tournament (`10` seeds × `256` ticks/cell, Live `Axon_Live_Bus` + `Axon_Event_64` CRC32 + `Tubulina-v2`)

| Habitat | `G0_RING_7E` (`7.0` m/t) | `G1_SERP_OPT` (`9.0` m/t) | `G2_SERP_BAD` (`9.0` m/t) | `G3_FANO_14E` (`14.0` m/t) | `G4_SPID_42E` (`42.0` m/t) | **`G5_PLAS_TUB`** (`7.1–7.8` m/t) |
| --- | :---: | :---: | :---: | :---: | :---: | :---: |
| `T_H1_CHIM` | **`2.144`** (`39.22%`) | `2.150` (**`41.68%`**) | `2.341` (`34.53%`) | `2.154` (`38.59%`) | `2.464` (`33.75%`) | `2.145` (`39.22%`, `98g/18d`) |
| `T_H2_COMP` | `2.909` (`31.95%`) | `3.027` (`30.16%`) | `3.339` (`26.72%`) | `3.034` (`30.78%`) | `3.206` (`28.55%`) | **`2.886` (`32.19%`**, `114g/29d`) |
| `T_H3_CASC` | **`2.712`** (`33.71%`) | `2.884` (`32.34%`) | `3.031` (`30.12%`) | `2.811` (`32.93%`) | `2.931` (`31.76%`) | `2.716` (**`33.95%`**, `79g/6d`) |
| `T_H4_WSTM` (`12.5%` wire storm) | **`2.920`** (`31.60%`, `0/2172`) | `3.083` (`29.80%`, `0/2851`) | `3.594` (`24.53%`, `0/2851`) | `3.056` (`29.88%`, **`4372/4372` CRC**) | `3.593` (`25.59%`, `0/13308`) | `3.021` (`31.21%`, **`2466/2466` CRC**, `125g/38d`, **`165` TubRep**) |
| **Wire Traffic** | `1,261.1 KiB` | `1,621.4 KiB` | `1,621.4 KiB` | `2,523.3 KiB` (`3× < K7`) | `7,566.6 KiB` | `1,281–1,403 KiB` (`5.4× < K7`) |

## Act III · Distributed Sparse Mesh Memory (`32` trials × `5` damage regimes)

| Damage Regime | `RAW_8B` (`8 B`) | `TINY_HOLO_112B` (`112 B`) | **`HOLOTSUGI_64B` (`64 B`, det)** | **`KINTSUGI_FANO` (`8,192 B`, sound)** |
| --- | :---: | :---: | :---: | :---: |
| `D1_ERASE_12` | `0/32` | `32/32` | **`32/32`** (`0`) | **`32/32`** (`32`) |
| `D2_ERASE_23` (`SAFE`) | `0/32` | `0/32` | **`32/32`** (`0`) | **`32/32`** (`32`) |
| `D3_ERASE_28` (`> SAFE`) | `0/32` | `1/32` | **`32/32`** (`0`) | **`32/32`** (`32`) |
| `D4_SCRIBBLE_3` (unmarked) | `0/32` | `9/32` | **`32/32`** (`32` det!) | **`32/32`** (`32`) |
| `D5_NODE_WIPE` | `0/32` | `32/32` | **`32/32`** (`0`) | **`32/32`** (`32`) |

## Act IV-A · `PALINDROMIA` Time-Rewind + `HOLOTSUGI` Spatial-Temporal Self-Repair (`H=4`, `BBM`, `256`-bit `Planes`)

| Regime | `RAW` | `HOLOTSUGI_ONLY` | `PAL_ONLY` (caught) | **`HYBRID_TSUGI_PAL` (rewind rescues)** |
| --- | :---: | :---: | :---: | :---: |
| `R1_ERASE_8` | `25/32` | `32/32` | `31/32` (`0`) | `31/32` (`31`) |
| `R2_ERASE_12` | `24/32` | `32/32` | `32/32` (`0`) | `32/32` (`32`) |
| `R3_HIDDEN_SCRIB3` (unmarked!) | `0/32` | `27/32` | `0/32` (`32` caught!) | **`32/32` (`5` rescued by rewind!)** |
| `R4_WIPE50_TSUGI_PAL` (`50/64` wiped!) | `21/32` | `3/32` | `28/32` (`11`) | **`31/32` (`28` rescued by rewind!)** |

## Act IV-B · `TUBULINA-V2` Microtubule Time-Rewind Syndrome Repair (`104 B` lattice, `64` ticks, `2 B/tick` log, ZERO backup copy)

| Regime | Hidden Flips | `REPAIRED_EXACT` | `HONEST_REFUSED` | `SILENT_WRONG` | `ROUTE_OK` |
| --- | :---: | :---: | :---: | :---: | :---: |
| `TUB_FLIP_1` | `1` | **`32/32`** | `0/32` | **`0/32`** | `32/32` |
| `TUB_FLIP_4` | `4` | **`32/32`** | `0/32` | **`0/32`** | `32/32` |
| `TUB_FLIP_8` | `8` | **`32/32`** | `0/32` | **`0/32`** | `32/32` |
| `TUB_FLIP_16` | `16` | **`32/32`** | `0/32` | **`0/32`** | `32/32` |
| `TUB_ADV_2SAMETICK` | `2` (same tick) | `0/32` | **`32/32`** | **`0/32`** | `32/32` |
