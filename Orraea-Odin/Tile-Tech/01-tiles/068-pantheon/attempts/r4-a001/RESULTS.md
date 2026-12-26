# PANTHEON-R4-a001 · Results Summary

**Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Receipt Chain:** `58` receipts · `3,712 B` · `chain_root = 0xf0082dc75087502b`  
**Determinism:** `run1 == run2` byte-identical (`SHA-256 0B0317BFB52555E0818877A6276306FC1979B56D947178CD778359CA3C0FCB46`)  
**Donor Custody:** `0/22` files changed (`paladin` `0/8`, `palindromia` `0/6`, `liquid_transducer-a003` `0/4`, `chronocyte` `0/4`)

## R4-G1 · Mutual Custody Rescue (`200` Trials × `7` Attack Profiles)

| Profile | `PALADIN_LST` Silent Wrong | `ISO_C` Exact / Caught / Silent | `ISO_D` Exact / Drop / Silent | `ISO_D` Max Dist |
|---|---:|---|---|---:|
| `clean` | `0` | **`200`** / `0` / `0` | **`200`** / `0` / `0` | `0` |
| `flip_1b` | `0` | **`200`** / `0` / `0` | **`200`** / `0` / `0` | `0` |
| `flip_2b_1blk` | `0` | **`200`** / `0` / `0` | **`200`** / `0` / `0` | `0` |
| `flip_6b_scattered` | `0` | **`200`** / `0` / `0` | **`200`** / `0` / `0` | `0` |
| `wt4_miscorrect` | **`200`** | `0` / **`200`** / `0` | **`200`** / `0` / `0` | `4` |
| `wt6_silent_bypass` | **`200`** | `0` / **`200`** / `0` | **`200`** / `0` / `0` | `6` |
| `wt6_6blk_36flips` | `0` *(block-5 `pad50`)* | `0` / **`200`** / `0` | **`200`** / `0` / `0` | **`29`** (`<= 40`) |

## R4-G2 · Full 3-Tier Stream (`50` Held-Out Streams × `512` Ticks, `20%` 1–2b + `12%` wt-6 bypass)

| Isomer | Learned | Whole Melts | Local Melts | Drops | Other-15 Acc | Drift Latency | Escalations |
|---|---:|---:|---:|---:|---:|---:|---:|
| `LST_ONLY` | `49/50` | **`103`** | `23` | `0` | `97.4%` | `79.0` | `0` |
| `PALADIN_LST` | `50/50` | **`4`** | `50` | `0` | `100.0%` | `61.3` | `0` |
| `PALINDROMIA_LST` | `50/50` | `0` | `50` | **`7,967`** | `100.0%` | `81.7` | `0` |
| **`ISO_C_3TIER_DROP`** | **`50/50`** | **`0`** | `50` | **`3,409`** (`2.34×` fewer) | **`100.0%`** | **`62.5`** | `0` |
| **`ISO_D_3TIER_HEAL`** | **`50/50`** | **`0`** | `50` | **`0`** | **`100.0%`** | **`55.1`** (fastest) | `3,409` |

## R4-G3 · Mandatory Red-Marker Control — Closest-Pair Forgery (`6043, 7045`, `d_H = 82`)

- Re-encoded `7045` forgery: `ISO_C = OK_CLEAN`, `ISO_D = OK_CLEAN` (expected: error-custody + origin-membership, NOT a keyed cryptographic MAC).
- `42`-bit directed corruption along `6043 → 7045`: **`ISO_C = DROPPED_TAMPER_CAUGHT`**, **`ISO_D = OK_PAL_HEALED (pkt=7045, dist=40)`**.

## R4-G5 · Struct Sizes & Native Latencies (Shared Host Caveat)

| Struct / Buffer | Size (B) |
|---|---:|
| `R4_Receipt_64` | `64` (`#align(64)`) |
| `R4_Bch_Codec` | `25,016` |
| `Lst_Cell_640` (donor) | `640` |
| Caller-owned Palindromia Codebook | `411,840` (`~402 KiB`) |

- `ISO_C` fast path: **`p50 = 429 ns`**, **`p95 = 564 ns`**
- `ISO_D` escalated radius-`40` heal: **`p50 = 18,200 ns`**, **`p95 = 32,000 ns`** (`~42×` p50 compute-vs-drop tradeoff)
