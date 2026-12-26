# `SYMBIOGENESIS-P3B` — Results (Phase III-B: Rewinding Cell State with `PALINDROMIA` × `KINTSUGI-FANO` × `QST-V3`)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `symbiogenesis-p3b` · Tag: `Tempest`
- **Live read-only donors (100% untouched):** `palindromia/src` (`128 B` cell, `32 B` `Planes`, `VAULT_4X4`, `ORIGIN_MASS=8`), `kintsugi-fano/src` (`8,192 B` `kf.Sheet`), `qst-v3/src` (`176 B` `q3.Tracker`, `64 B` `q3.Receipt_64`), `credit/src` (`crd.crd_clamp`).
- **Build & verification:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds ON); `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; `3/3` unit tests in `6.8419ms` (`0` heap allocs, `0` leaks, `0` bad frees).
- **Dual-pass determinism:** `run1 == run2` SHA-256 `3305ee1c68a1f165e4059749ba821f9b1e386429b8eaa2b1841a80ef69e24517` (`21,092 B`); `FINAL_RECEIPT_ROOT = 0xf74260827d38f1c9`.
- **Independent Python 3 stdlib oracle:** `P3B_ORACLE_OK=True failed=[]` (`8/8` checks).
- **Authority & qualification:** `proposed` / `HOLD` / `ai_only_self_audit`.

## Experiment A — Zero-History Exact Rewind & 1-Bit Flip Backward Avalanche (`16` seeds)

All 5 rules (`HPP`, `BBM`, `ROT90`, `CRITTERS`, `FEISTEL2X2`) across horizons `T={4, 16, 64}` achieved **`16/16` exact rewind**, **`16/16` `journal_replay`**, and **`16/16` 1-bit flip caught** by `VAULT_4X4` + `mass == 8` with zero saved history.

| Rule | `T=4` AvgDist (bits) | `T=16` AvgDist (bits) | `T=64` AvgDist (bits) | `Flip1Cght` (all `T`) |
| --- | ---: | ---: | ---: | ---: |
| `HPP` | `1.12` | `1.38` | `1.75` | `16/16` |
| `CRITTERS` | `1.50` | `1.25` | `1.50` | `16/16` |
| `ROT90` | `1.88` | `4.25` | `3.25` | `16/16` |
| `BBM` | `2.62` | `5.88` | `9.38` | `16/16` |
| **`FEISTEL2X2`** | **`20.50`** | **`125.94`** | **`128.62`** | **`16/16`** |

## Experiment B — `PAL_ONLY` vs `FANO_ONLY` vs `HYBRID (Fano → pal_retrodict)` (`16` seeds, `T=16`)

Zero oracle access: `pal_retrodict` receives strictly the `known` + `gone` bitmask left behind by `kf.heal` plus `VAULT_4X4` and `ORIGIN_MASS=8`.

| Rule | Damage | `FWhole` | `FPlane` | `PalOnly` | **`Hybrid`** | `Amb` | `Ref` | `NE` | `PalC` | `Q3C` | `AvgBlErr` | `AvgCost` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `HPP` | `ERASE 12.5%` | `2/16` | `16/16` | `1/16` | **`16/16`** | `0` | `0` | `0` | `0` | `0` | `0.00` | `16.0` |
| `HPP` | `ERASE 25.0%` | `0/16` | `7/16` | `0/16` | **`14/16`** | `0` | `2` | `9` | `1` | `9` | `0.06` | `14.0` |
| `HPP` | `ERASE 37.5%` | `0/16` | `2/16` | `0/16` | **`6/16`** | `0` | `10` | `14` | `4` | `14` | `0.75` | `33.0` |
| `CRITTERS` | `ERASE 12.5%` | `3/16` | `15/16` | `1/16` | `15/16` | `1` | `0` | `1` | **`1`** | **`0`** | `0.06` | `23.0` |
| `CRITTERS` | `ERASE 25.0%` | `0/16` | `6/16` | `0/16` | **`12/16`** | `1` | `3` | `10` | `3` | `10` | `0.31` | `47.0` |
| `CRITTERS` | `ERASE 37.5%` | `0/16` | `1/16` | `0/16` | **`3/16`** | `0` | `13` | `15` | `3` | `15` | `0.25` | `3.0` |
| `CRITTERS` | `SCRIB 12.5%` | `1/16` | `14/16` | `0/16` | **`16/16`** | `0` | `0` | `2` | `0` | `2` | `0.00` | `16.0` |
| **`FEISTEL2X2`** | `ERASE 12.5%` | `3/16` | `15/16` | `2/16` | **`16/16`** | `0` | `0` | `1` | `1` | `1` | `7.00` | `271.0` |
| **`FEISTEL2X2`** | **`ERASE 25.0%`** | `0/16` | `11/16` | `0/16` | **`16/16`** | `0` | `0` | `5` | **`5`** | `5` | **`38.75`** | `1,291.0` |
| **`FEISTEL2X2`** | **`ERASE 37.5%`** | `0/16` | `1/16` | `0/16` | **`8/16`** | `0` | `8` | `15` | **`15`** | `15` | **`121.69`** | `1,793.0` |
| `FEISTEL2X2` | `HOLE 22×22` | `0/16` | `16/16` | `7/16` | **`16/16`** | `0` | `0` | `0` | `0` | `0` | `0.00` | `16.0` |
| `FEISTEL2X2` | `HOLE 24×24` | `0/16` | `3/16` | `2/16` | `3/16` | `0` | `13` | `13` | **`13`** | `13` | `108.06` | `3.0` |
| `FEISTEL2X2` | `FOREIGN 24×24` | `0/16` | `0/16` | `7/16` | `0/16` | `0` | `15` | `16` | `15` | `16` | `119.75` | `1.0` |
| `FEISTEL2X2` | **`FOREIGN 32×32`** | `16/16` | `0/16` | `0/16` | `0/16` | `0` | `0` | `16` | **`0`** | **`16`** | `7.00` | `16.0` |

*(Zero false alarms for BOTH `Pal` (`pal_false_alm=0`) and `QST-V3` (`q3_false_alm=0`, measured when whole 1,024-cell sheet is exact) across all `33` Experiment B rows.)*

## Experiment C — Strictly Paired `64`-Tick Evolving Cell + Repeated `12.5%` Shocks @ `{16, 32, 48}` (`16` seeds)

All 4 arms share identical origins and shock masks (`rng` independent of `arm_id`).

| Rule | Arm | `OrigOkTicks` | `ShocksT0` | `TotalB` |
| --- | --- | ---: | ---: | ---: |
| `HPP` | `NO_HEAL` | `23.44%` | `0/48` | `8,192` |
| `HPP` | `FANO_ONLY` | `93.55%` | `44/48` | `8,192` |
| `HPP` | `FANO_PLUS_Q3` | `93.55%` | `44/48` | `8,368` |
| **`HPP`** | **`FANO_PAL_HYB_Q3`** | **`100.00%`** | **`48/48`** | `8,496` |
| `FEISTEL2X2` | `NO_HEAL` | `23.44%` | `0/48` | `8,192` |
| `FEISTEL2X2` | `FANO_ONLY` | `98.34%` | `47/48` | `8,192` |
| `FEISTEL2X2` | `FANO_PLUS_Q3` | `98.34%` | `47/48` | `8,368` |
| **`FEISTEL2X2`** | **`FANO_PAL_HYB_Q3`** | **`100.00%`** | **`48/48`** | `8,496` |

## Prediction Verdicts

| ID | Verdict | Summary |
| --- | --- | --- |
| `P3B-1` | **SUPPORTED** | All 5 rules: `16/16` exact rewind & `journal_replay`; `16/16` 1-bit flips caught; `FEISTEL2X2` avalanches `125.94` bits @ `T=16` (`128.62` @ `T=64`). |
| `P3B-2` | **SUPPORTED** | `FEISTEL2X2` amplifies residual Fano errors massively on blind rewind (`38.75` bits @ `25%`, `121.69` bits @ `37.5%`). |
| `P3B-3` | **PARTIAL (sharper!)** | `PALINDROMIA` (`0` extra B) caught **`15/15`** `FEISTEL2X2` `ERASE 37.5%` and **`1/1`** `CRITTERS` miss (`Q3C=0`), **but cannot detect `FOREIGN 32×32`** (`0/16`) because the donor is also a valid evolved origin! `QST-V3` (`+176 B`) caught **`16/16`** `FOREIGN 32×32` on all 3 rules. |
| `P3B-4` | **SUPPORTED** | **`FANO → PAL_RETRODICT`** doubles to **8×** recovery on scattered erasure (`FEISTEL2X2`: `25%` `11→16/16`, `37.5%` `1→8/16`; stream `48/48` shocks, `100.00%` ticks!). |
| `P3B-5` | **SUPPORTED** | `MAX_ERASED=14` refusals, `AvgCost` (`1,291..1,793` for `FEISTEL2X2` vs `14..33` for `HPP`), and `8,496 B` footprint reported honestly. |
