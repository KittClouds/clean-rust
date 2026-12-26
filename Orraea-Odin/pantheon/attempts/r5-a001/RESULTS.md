# PANTHEON-R5-a001 · Results Summary

**Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Receipt Chain:** `31` receipts · `1,984 B` · `chain_root = 0xa94a96d045eac779`  
**Determinism:** `run1 == run2` byte-identical (`SHA-256 3B85D705D34572EFBEF86FF14EB05B5BFC3789D28FD9A702A1DAD60E392E6247`)  
**Donor Custody:** `0/22` files changed (`ntt/src` `0/6`, `symphonia/src` `0/16`)

## R5-G1 · Long-Horizon Discovery Matrix (`W = 2048`, `30` Trials × `9` Scenarios)

| Scenario | Pass / Refused | False Positives |
|---|---:|---:|
| `single_long_clean` | **`30/30`** | `0` |
| `single_long_noisy_20pct` | **`24/30`** | `2` |
| `single_long_blackout160` | **`30/30`** | `0` |
| `two_coprime_long` (peeling) | **`30/30`** | `0` |
| `short_plus_long_crt` | **`30/30`** | `0` |
| `alias_2g_3g_trap` | **`30/30`** | `0` |
| `pure_poisson_1_32` | **`30/30`** | `0` |
| `pure_poisson_1_16` | **`29/30`** | `1` |
| `too_long_p380` | **`30/30`** | `0` |

## R5-G2 · TEMPOLOGOS Short×Long CRT Coincidence

- `30` short (`[7..61]`) × long (`[67..251]`) pairs: **`122,880 / 122,880` ticks exact (`0` mismatches)**.
- `10/10` incompatible non-coprime pairs cleanly returned **`REFUSED_INCOMPATIBLE`**.

## R5-G3 · `8,192`-Tick Streaming Lifecycle with `t = 4096` Shift (`20` Streams)

| Isomer | Settled F1 | TP / FP / FN | Total NTT Calls (Mean/Stream) |
|---|---:|---|---:|
| `SYMPHONIA_64_ONLY` | `0.000` | `0 / 0 / 602` | `0` (`0.0`) |
| `ISO_B_NTT_ONCE` | `0.498` | `304 / 314 / 298` | `20` (`1.0`) |
| `ISO_A_NTT_POLL` | **`0.953`** | `548 / 0 / 54` | `980` (`49.0`) |
| **`ISO_D_EVENT_GATED`** | **`0.941`** | `535 /` **`0`** `/ 67` | **`42` (`2.1`, `23.3×` fewer than polling!)** |

## R5-G4 · Mandatory Red-Marker Control — `±1` Tick Arrival Jitter (`30` Trials)

- Recovered: **`1/30`** · Refused (`REFUSED_NO_RHYTHM`): **`28/30`** (`1` false period).

## R5-G6 · Struct Sizes & Native Latencies (Shared Host Caveat)

| Struct / Buffer | Size (B) |
|---|---:|
| `R5_Receipt_64` | `64` (`#align(64)`) |
| `R5_Stream_State` | `106,784` |
| `ntt.Ctx` struct | `3,752` |
| `ntt.Ctx` scratch (`logn=12`) | `720,896` |

- `r5_ntt_discover_2048`: `p50 = 154,200 ns`, `p95 = 222,300 ns`
- `ISO_D` locked tick (NTT asleep): `p50 = 760 ns`, `p95 = 1,127 ns`
- `sym.tl_tick` compiled coincidence: **`p50 = 3 ns`**, **`p95 = 5 ns`**
