# JESTERNOMICS-a001 (`The Living Court`) — Results & Hillclimb Summary

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `jesternomics-a001` (`Orraea-Odin/jesternomics/`)
- **Status / Authority / Qualification:** `completed` · `proposed` · `HOLD` (AI-only self-audit; no independent human adjudication)
- **Charter Pin:** `owner-go-jesternomics-a001-living-court-v01` (`r-orraenix-0e7e3aa1d2af71e1ca0e5d2a5b64787678e6d3e93910083f033ec39e6596db7d`)
- **Holdout Lock:** `JN1-HOLDOUT-LOCK.json` (SHA-256 `0f779544fa0383762160998841f221bab1bb63784b5b1269f705d3320ae514fe`, commitment `42001b7f20dc256fdb64d43011ef12b4951b51c066d5cae6baa1209bae8e7950`, written before any hillclimb code)
- **Compiler / Hygiene:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks ON, `float_hits = 0`, `bright_eye_hits = 0`, `3/3` tests (`312.7048ms`), `0` leaks, `0` bad frees, `0` warm allocs (`256` cycles), total suite `~250–270 ms`
- **Determinism:** Two-pass byte-identical `RUN-01 == RUN-02` across `RECEIPT` (`f6e6d799086c663f052f88cdc3153a428e18baa6253518af27cd4c40b26f6784`), `HILLCLIMB-LOG` (`8f4e52561d1872e47f996ec7652a5ba8afe3b1ed1427bfe342485c33055ba788`), and `BETS-LEDGER` (`07f5ff36d08b28eb7f7494ecfadc5dd81b5d372e5b0e244c804cea6243d78138`)

---

## 1. Exact Baselines (`JN1-G1`–`JN1-G5`)

- **`JN1-G1` Struct ABI:** `Coalition_Lattice_512 = 512 B`, `Coalition_Credit_64 = 64 B`, `Router_State_64 = 64 B`, `Molt_Ledger_64 = 64 B`, `Jester_Economy_Core = 768 B (<= 32 KiB)`.
- **`JN1-G2` (`J-02b` Exact `32,768`-Bit Truth-Vector Exchange):** Exact RNG-free parity with `PreGO-01`:
  - Banks (unique / evals): `DX 182/411`, `NA 107/281`, `DA 126/258`, `NX 57/281`, `XA 482/1062`, `DN 27/40`, `DXNA 817/1486`.
  - `270` targets (`[30, 60, 60, 120]`): `isolated = 30`, `round2 = 90`, `scheduled_single = 90` (`serial_eq_r2 = true`), `unified = 150`.
  - Index audit (`512` sparse-guard traps, `32,768` AND rows): **`and_mismatches = 0`** (`bitmask = 64,688` vs `naive = 2,097,152`, `-96.9%`), **`multimap_missed = 0`** (`overflows = 0`) vs **`last_only_missed = 507 / 512`** (`idx_build = 278,528`, `coll_scan = 512`, `verify = 512`).
- **`JN1-G3` (`J-03` Exact `128`-Coalition `5,040` Shapley & `448`-Op Mobius):** `total_perm_mismatch = 0`, `total_recon_err = 0`, conservation `true` on all `6` games:
  - `B = 700`: forced `34` (`min_phi = -46,416`) vs optional **`96`** (`2.82×`, `min_phi = 0`, `trunc k2/k3 = 92 / 258`).
  - `B = 1400`: forced `108` (`min_phi = -39,096`) vs optional **`150`** (`mask 64 = DXNA`, `trunc = 288 / 576`).
  - `B = 2800`: forced `126` (`min_phi = -38,712`) vs optional **`150`** (`trunc = 144 / 387`).
  - `B ∈ {5600, 11200, 20000}`: `150 / 150` (`trunc = 120 / 30`).
  - Controls: `select_triple` `trunc = [100, 0]`, `phi = [168000×3, 0×4]`; `fourth_order` `trunc = [100, 100]`, `phi = [126000×4, 0×3]`.
- **`JN1-G4` (`J-04` Developmental Routing, Odin xorshift64 RNG):**
  - `repeat` (`5 ep`): `sentinel = 6,264` (`153,964` work, `calls = [3200, 456, 0, 0, 0]`) vs `routed = 4,260` (`481,279`) vs `fixed = 4,025` (`570,417`).
  - `novel` (`3 ep`, **`0` cache hits**): `sentinel = 3,571 / 4,032 (88.6%)` (`235,481` work, **`calls = [3212, 1344, 1344]`**, `-33.3%` work vs `routed = 2,602` at `353,212`). `novel_serial == novel_sentinel` (`true`).
  - `remap` (`5 ep`): `sentinel` drops to `4,422` (`680,717` work).
- **`JN1-G5` (`J-05` 3-Bank Selective Molting):** On **all 3 banks** (`dev_50000`, `fresh_85000`, `replica_96000`), `adaptive` wins all 4 single shocks (`32/32` seeds beating `persistent`, beating `full`, `rotated`, `hybrid`, `nrd`) with stationary overhead **`+0.58%`, `+0.80%`, `+0.53%`** (`< 1%`). `persistent` still wins `stationary`; `nrd` still wins `joint`.

---

## 2. Open Hillclimb Arenas (`JN1-G6`, Untouched Holdouts)

### Arena A · `HC-J04-Molt` — **`SWAM`** (local per-key molting wins every betrayal regime, `0` regression)

| Holdout Mode (`32` seeds) | `sentinel` | **`sentinel_molt`** | `sentinel_halve` | `sentinel_sticky2` | `sentinel_global` |
|---|---:|---:|---:|---:|---:|
| `repeat` | `6,258` (`155,546`) | **`6,258` (`155,546`)** | `6,258` | `6,258` | `5,979` (`SANK`) |
| `novel` | `3,566` (`237,194`) | **`3,566` (`237,194`)** | `3,566` | `3,566` | `3,482` (`SANK`) |
| `remap` (full) | `4,530` (`677,832`) | **`4,924` (`544,938`, `-19.6%`)** | `4,852` | `4,822` | `4,484` (`SANK`) |
| `partial_remap_1` | `5,620` (`365,674`) | **`5,793` (`299,354`, `-18.1%`)** | `5,756` | `5,752` | `5,313` (`SANK`) |
| `partial_remap_2` | `5,011` (`533,571`) | **`5,308` (`432,362`, `-19.0%`)** | `5,265` | `5,271` | `4,825` (`SANK`) |
| `unseen_novel` (7 new recipes) | `3,412` (`279,856`) | **`3,412` (`279,856`)** | `3,412` | `3,412` | `2,970` (`SANK`) |
| `unseen_remap` | `3,808` (`759,673`) | **`4,319` (`636,801`, `-16.2%`)** | `4,242` | `4,220` | `3,476` (`SANK`) |

Matched serial rival `serial_eq_molt = true`.

### Arena B · `HC-J03-Online` — **`SWAM` on Coverage** (probe-cost caveat in Negative Results)

Holdout slice: `135` unseen targets (`dev = 135`, zero peeking).

| Budget | `forced_all7` | `serial_dxna` | `online_ucb` | **`online_halving`** (mask) | `online_2tier` | Offline `V_B*` Ceiling |
|---:|---:|---:|---:|---:|---:|---:|
| `700` | `18` | `29` | `29` | **`34`** (`4 = DA`) | `26` | `52` |
| `1,400` | `60` | **`82`** | `67` | **`82`** (`64 = DXNA`) | `30` (`SANK`) | `82` |
| `2,800` | `68` | **`82`** | `67` | **`82`** (`65 = DX+DXNA`) | `80` (`-26.3%` cost) | `82` |

### Arena C · `HC-J02b-Exchange` — **`SWAM` (Cracked `60/60` `twist` + `60/60` `SELECT`!)**

- **Grade II Instrument Exchange** (`DX` exports `5 D(a) + 15 X(a, b)` → `120` `instrument & atom` products in `NA`):
  - **`g2_inst`: `150 / 270` (`[30, 60, 60, 0]`)**, full billed cost **`57,616`** (`692` gen + `120` exch + `56,654` lookup + `150` verify) — **`2.41×` cheaper** than `Unified DXNA` (`150 / 270`, **`139,020`** billed) and cheaper than baseline `iso_r2` (`90 / 270`, `64,255`).
  - Matched serial worker `serial_eq_g2 = true` (proving **algebraic factoring**, not parallelism, wins!).
- **60 Held-Out `SELECT(g, u, v)` Guarded Targets:**
  - Multimap `SELECT` Exchange: **`60 / 60`** solved, **`19,621`** full billed (`17,340` idx build + `2,161` coll scan + `120` verify).
  - `Unified DXNA` XOR scan: **`0 / 60`** solved (`49,020` billed).

### Arena D · `HC-J05-Causal` — **`MIXED` (`D1 burst_ow` `SWAM` on `joint`; `D2` beat full-reset, trailed `persistent` on `law`/`stat`)**

- **(D1) `burst_ow`** (1-step `±1` overwrite during multi-channel streaks): **`joint = 246,900`** — beats **`nrd` (`253,792`) by `-6,892`** and `adaptive` (`258,916`) by `-12,016` with `0` regression on `stationary` (`213,408`) or `bias` (`224,036`), while giving back `+4.9k..+5.4k` on single shocks (`law/price/gauge`).
- **(D2) Blinded Coupled-Output (`probe_cost = 3`/probe):** `d2_blind_probe_smart` crushed `d2_blind_full_reset` on all 4 regimes (`-25.4%` `law`, `-26.3%` `bias`) and beat `d2_persistent` on `bias` (`88,298 vs 100,564`), cutting `wrong` by `59%–70%` — yet probe cost kept it behind `d2_persistent` on `law` (`88,154 vs 79,732`), `stat` (`80,819 vs 61,972`), and `joint` (`96,667 vs 79,864`).

---

## 3. Child-Process `Cold-H` & 10-Bet Ledger (`JN1-G7`)

- **Separate OS Child Processes (`mnemosyne-bc01` `a007`, `0x00020500`):** `12` records (`512 B` lattice + `64 B` credit + `64 B` router + `64 B` molt/order), `inc = 1 -> 2`, `reopen_payload_bytes = 0`, `reopen_payload_sha_checks = 0`, `max_live_handles = 0`, `corrupt_frame_rejected = true`, reloaded router **`42 / 42` solved in `42` calls (`1.00` call/task)** on fresh novel tasks, digest `6e9d24b9093561ed545126e12236710bd15849060ff1e520a9a53ff35ec9f604`.
- **Honest 10-Bet Verdicts:** `JN-Bet-01..07` **`SUPPORTED`**, `JN-Bet-08` **`BOUNDED_MIXED`**, `JN-Bet-09` **`BOUNDED_MIXED`** (serial rivals match every exchange/routing win!), `JN-Bet-10` **`BOUNDED_MIXED`** (`J-06`/`J-07` remain for `JESTERNOMICS-a002`).
