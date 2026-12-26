# `spider-vs-serpent-a001` · Combinatorix Results Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run:** `spider-vs-serpent-a001`  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Toolchain:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds checks ON)  
**Static hygiene (`src/*.odin`):** `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`  
**Unit tests:** `2/2` passed in `459.9131ms` (`0` warm allocs, `0` leaks, `0` bad frees, exact Spider permutation invariance verified, `6` msgs/tick verified)  
**Determinism:** `run1 == run2` [svs_raw.json](file:///C:/orraea-odin-target/spider-vs-serpent-a001/run1/svs_raw.json) (`51,738 B`, SHA-256 `3ee534e35e1d3437655d8bd824603face38aefb7b9c784dd70a68630e77b1407`)  
**Final receipt root:** `0xea045c6ebc61ef89`  
**Oracle:** `SVS_ORACLE_OK=True` (`6/6` checks passed, `failed=[]`)  
**Matched creature envelope:** `sizeof(Svs_Organ)=5,936 B`, `sizeof(Svs_Creature)=23,792 B`, `msgs_per_tick=6` (identical across SPIDER and SERPENT)  
**Live frozen Tile-Tech seed organs (`7`, read-only):** `CAP` (`080-cap-frozen`), `WAL` (`067-walshveil`), `YGG` (`061-yggdrasil`), `HOL` (`019-holo`), `CRD` (`021-credit`), `QST` (`075-qst` / `qst-v3`), `HOM` (`016-homeostasis`)

## Part 1 · Full `C(7, 4) = 35` Quartets × `6` Habitats (`12` paired seeds = `5,040` runs)

| Habitat | Spider Wins | Serpent Wins | Ties | Best SPIDER (MAE, Near±1%) | Best SERPENT (MAE, Near±1%) |
| --- | :---: | :---: | :---: | --- | --- |
| `H1_CHIMERA` | `11/35` | **`24/35`** | `0` | `CAP+WAL+HOL+CRD` (`1.8411`, `46.54%`) | **`CAP+WAL+HOL+CRD` (`1.7997`, `48.10%`)** |
| `H2_NOIS_SH` | `17/35` | `18/35` | `0` | **`CAP+WAL+YGG+HOL` (`2.3529`, `32.27%`)** | `CAP+WAL+YGG+HOL` (`2.3714`, `33.88%`) |
| `H3_COMP_3B` | `16/35` | `19/35` | `0` | **`CAP+WAL+YGG+HOL` (`2.3094`, `43.36%`)** | `CAP+WAL+YGG+HOL` (`2.4914`, `36.95%`) |
| `H4_CASCADE` | `11/35` | **`24/35`** | `0` | **`CAP+WAL+HOL+CRD` (`2.2745`, `42.68%`)** | `CAP+WAL+HOL+CRD` (`2.2794`, `42.11%`) |
| `H5_LOC_DRF` | **`23/35`** | `12/35` | `0` | **`CAP+YGG+HOL+CRD` (`3.0326`, `34.35%`)** | `CAP+YGG+HOL+CRD` (`3.1047`, `33.18%`) |
| `H6_NOISE` (null) | `15/35` | **`20/35`** | `0` | **`CAP+WAL+YGG+CRD` (`2.0807`, `37.79%`)** | `CAP+WAL+YGG+CRD` (`2.0883`, `37.42%`) |
| **Total (`210` cells)** | **`93`** (`44.3%`) | **`117`** (`55.7%`) | **`0`** | — | — |

### Top-5 Pooled Quartets Across Structured Habitats `H1..H5` (`19,200` ticks/quartet)

| Rank | Top SPIDER Quartet | MAE | Near±1% | Top SERPENT Quartet (canonical order) | MAE | Near±1% |
| :---: | --- | ---: | ---: | --- | ---: | ---: |
| `#1` | **`CAP+WAL+YGG+HOL`** | **`2.3826`** | **`39.46%`** | **`CAP+WAL+YGG+HOL`** | `2.4233` | `39.03%` |
| `#2` | `CAP+WAL+HOL+CRD` | `2.4545` | `38.16%` | `CAP+WAL+HOL+CRD` | `2.4556` | `37.65%` |
| `#3` | `CAP+WAL+YGG+CRD` | `2.4880` | `38.02%` | `WAL+YGG+HOL+CRD` | `2.5097` | `37.57%` |
| `#4` | `WAL+YGG+HOL+HOM` | `2.5043` | `37.39%` | `CAP+WAL+HOL+HOM` | `2.5620` | `36.01%` |
| `#5` | `WAL+YGG+HOL+CRD` | `2.5076` | `37.21%` | `CAP+YGG+HOL+CRD` | `2.5798` | `34.86%` |

- **Biggest pooled SPIDER advantage:** `CAP+WAL+YGG+HOM` (`-0.1318` MAE vs canonical Serpent).
- **Biggest pooled SERPENT advantage:** `CAP+HOL+QST+HOM` (**`-0.6314` MAE** vs Spider).

## Part 2 · Full `4! = 24` Order Permutations on 3 Seed Quartets (`8` seeds × `H1..H5` = `3,456` runs)

| Seed Quartet | SPIDER MAE (`inv`) | Best SERPENT Order (MAE) | Worst SERPENT Order (MAE) | Serpent Beats Spider |
| --- | :---: | --- | --- | :---: |
| `CAP+WAL+YGG+QST` | `2.9008` (`true`, `37130`) | **`WAL → QST → YGG → CAP`** (`2.6731`, `34216`) | `CAP → YGG → WAL → QST` (`2.9934`, `38315`) | **`20 / 24`** |
| `CAP+HOL+CRD+HOM` | **`2.6414`** (`true`, `33810`) | `HOM → CRD → CAP → HOL` (`2.6406`, `33800`) | `HOL → CAP → CRD → HOM` (`2.7680`, `35431`) | **`1 / 24`** *(Spider wins `23/24`!)* |
| `CAP+WAL+CRD+QST` | `2.8830` (`true`, `36902`) | **`WAL → QST → CRD → CAP`** (`2.6541`, `33972`) | `CAP → CRD → WAL → QST` (`3.0013`, `38416`) | **`20 / 24`** |

- **`perm_spider_diff = 0`:** SPIDER is strictly `0.0000` MAE sensitive to organ slot ordering.
- **Causal pipeline law discovered:** On both `QST` quartets, Serpent's optimal ordering places fast spectral front-end **`WAL` at `A`**, conditional gate **`QST` at `B`** (inside the `C ⇢ B` inner loop), **`YGG`/`CRD` at `C`**, and slow law crystallizer **`CAP` at `D`** (driving the `D → A` outer loop) — improving MAE by **`-0.320` to `-0.347`** over the worst ordering (`CAP` at `A`, `QST` at `D`).
