# PANTHEON-R6-a001 · Results Summary

**Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Receipt Chain:** `13` receipts · `832 B` · `chain_root = 0xd30b3ed9c97ae5cd`  
**Determinism:** `run1 == run2` byte-identical (`SHA-256 7B5CEDD4FC6B4B43C7BCF1B4B6FEB98381934442ED6F8640DC12BE2F79B46804`)  
**Donor Custody:** `0/27` files changed (`holo/src` `0/7`, `walshveil/src` `0/12`, `paladin/src` `0/8`)

## R6-G1 · Codebook-Free Arbitrary-Payload Superposition (`20` Trials × `K`)

| Isomer | `K=1` | `K=2` | `K=3` | `K=5` | `K=8` | `K=16` |
|---|---:|---:|---:|---:|---:|---:|
| `HOLO_SDM_ONLY` | `20/20` | `0/20` | `0/20` | `0/20` | `0/20` | `0/20` |
| `ISO_A_SDM_BCH` | `20/20` | `0/20` | `0/20` | `0/20` | `0/20` | `0/20` |
| `ISO_B_WV_HOLO` | **`20/20`** | **`20/20`** | **`20/20`** | **`20/20`** | **`20/20`** | **`20/20`** |
| `ISO_C_COMPACT_4X16` | **`20/20`** | **`20/20`** | **`20/20`** | **`20/20`** | **`20/20`** | **`20/20`** |
| **`ISO_D_BITLANE_HEAL`** | **`20/20`** | **`20/20`** | **`20/20`** | **`20/20`** | **`20/20`** | **`20/20`** |

## R6-G2 · Exact Superposed CRUD (`16×16 = 256` Records, `500` Upserts, `100` Deletes, `50` Re-Inserts)

- `ISO_B`, `ISO_C`, `ISO_D`: **`206 / 206` live exact**, **`100 / 100` deleted `R6_FLAG_KEY_NOT_FOUND`**, zero full-bank rebuilds.

## R6-G3 · Closing `walshveil` N15 at 100% Fill (`k = 16`, `100` Trials × `3` Attacks)

| Attack | `ISO_B` Silent | `ISO_C` Det / Silent | `ISO_D` Det / Silent / HealAll16 |
|---|---:|---|---|
| `coarsen_low4` | `0/100` *(sign intact on `dim=64`)* | **`100/100`** / `0` | **`100/100`** / `0` / `0` |
| `stealth_1lane_32` | **`100/100`** | **`100/100`** / `0` | **`100/100`** / `0` / `0` |
| `stealth_2lane_32` | **`100/100`** | **`100/100`** / `0` | **`100/100`** / `0` / `3` |

*(See `NEGATIVE-RESULTS.md` for why a single-frame `±32` shift moves half of a random bipolar bank from `-1 → -3` (`oob` refusal) rather than flipping sign `+1 → -1` (`OK_HEALED_ALL`).)*

## R6-G4 · Mandatory Red-Marker Controls

- `3`-lane stealth `±32` tamper (`50` trials): **`50 / 50` safely refused (`CAUGHT_TAMPER_REFUSED`, `0` silent wrong)**.
- `4`-lane adversarial wt-6 BCH64 codeword subset: **`four_lane_miscorrected = true`**, `four_lane_oob_flagged = false` (documents exact `t = 2` BCH64 boundary).

## R6-G6 · Struct Sizes & Native Latencies (Shared Host Caveat)

| Struct / Footprint | Size (B) |
|---|---:|
| `R6_Receipt_64` | `64` (`#align(64)`) |
| `R6_Bch_Codec` | `25,016` |
| `Holo_SDM16` | `28,992` |
| `ISO_C` frames + key directory | **`10,368`** (`12.8×` smaller than `ISO_D`) |
| `ISO_D` frames + key directory | `133,248` |

- `ISO_C`: `r6_get` **`p50=141 ns`**, `p95=246 ns` · `r6_upsert` **`p50=285 ns`**, `p95=458 ns`
- `ISO_D`: `r6_get` **`p50=421 ns`**, `p95=759 ns` · `r6_upsert` **`p50=1,477 ns`**, `p95=2,146 ns`
