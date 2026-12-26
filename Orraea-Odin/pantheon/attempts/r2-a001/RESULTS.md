# PANTHEON-R2-a001 · Results Summary

**Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Receipt Chain:** `387` receipts · `24,768 B` · `chain_root = 0xc168519b0588d388`  
**Determinism:** `run1 == run2` byte-identical (`SHA-256 585FB72E86BAB7B7DC5AA9D6AFB78FEF79B52AF48E320695310A7805AF10B1E3`)  
**Donor Custody:** `0/20` files changed (`11/11` `yggdrasil/src` + `9/9` `ferryman/src`)

## R2-G1 · Bidirectional `W_1` Calibration (`256` pts, `16D` ultrametric `4x4`, `60` transports)

| Weighting | Pairwise Rank Concordance vs Exact Euclidean `W_1` | `fm.op_plan` Mismatches |
|---|---:|---:|
| **`YGG_CAL_TIDE`** | **`79.6%`** (`+20.5 pp` vs uncalibrated) | **`0`** |
| `YGG_UNIF_TIDE` | `59.1%` | — |
| `RAW_ID_TIDE` | `59.1%` | — |

*(Honest note: `79.6%` beats both controls by `+20.5 pp`, slightly below the `85%` stretch goal; logged in `NEGATIVE-RESULTS.md`.)*

## R2-G2 · 4-Phase Dynamic Lifecycle (`8` seeds × `48` epochs × `32` queries = `12,288` Top-10)

| Arm | Total Ratio vs Flat | Exact Errs | Rebuilds | Resurrections | Ph1 / Ph2 / Ph3 / Ph4 |
|---|---:|---:|---:|---:|---|
| `FLAT_SCAN` | `1.000×` | `0` | `0` | `0` | `1.000 / 1.000 / 1.000 / 1.000` |
| `FIXED_REBUILD_8` | `0.619×` | `0` | `40` | `0` | `0.221 / 0.253 / 1.358 / 0.548` |
| `YGG_RENT_ONLY` | `0.603×` | `0` | `0` | `0` | `0.123 / 0.176 / 1.015 / 1.000` |
| `ISO_A_BLIND_TIDE` | `0.497×` | `0` | `24` | `0` | `0.131 / 0.250 / 1.263 / 0.247` |
| `ISO_B_TIDE_PROBE` | `0.461×` | `0` | `8` | `7` | `0.131 / 0.256 / 1.040 / 0.318` |
| **`ISO_D_TIDE_RENT_PROBE`** | **`0.461×`** | **`0`** | **`8`** | **`7`** | **`0.131 / 0.256 / 1.040 / 0.318`** |

## R2-G3 · Query-Only Shift (`0` point moves, `tide.work == 0`, `64` uniform queries)

| Arm | `tide.work` | Query Ratio vs Flat | Materialized at End | Exact Errs |
|---|---:|---:|---|---:|
| `ISO_B_TIDE_PROBE` | `0` | `1.070×` | `true` (blind to query shift) | `0` |
| **`ISO_D_TIDE_RENT_PROBE`** | `0` | **`1.010×`** | **`false`** (RENT dropped cleanly) | **`0`** |

## R2-G4 · Mandatory Red-Marker Control: Rigid `+1500` Global Shift

| Frame | Crossings | `tide.work` | Threshold Triggered |
|---|---:|---:|---|
| Uncentered (`+1500`) | **`665`** | **`5,424,287`** | **`true`** (`R2_FLAG_RIGID_FALSE_TRIG`) |
| Mean-centered (frame restored) | **`0`** | **`0`** | `false` |

## R2-G6 · Struct Sizes & Native Timings (Shared Host Caveat)

| Struct | Size (B) |
|---|---:|
| `R2_Receipt_64` | `64` (`#align(64)`) |
| `R2_Dynamic_State` | `59,264` |
| `Zoom_Node` (donor) | `32` |
| `Zoom_Tree` (donor) | `152` |
| `Tide` (donor) | `57,368` |

- `r2_expand_moved` (32 pts): `p50 = 10,200 ns`, `p95 = 11,800 ns`
- `r2_track_moves` (32 pts): `p50 = 2,900 ns`, `p95 = 3,000 ns`
- `r2_probe_clusterable` (64 pts): `p50 = 44,200 ns`, `p95 = 54,800 ns`
- `zoom_topk`: `p50 = 1,400 ns`, `p95 = 2,900 ns`
