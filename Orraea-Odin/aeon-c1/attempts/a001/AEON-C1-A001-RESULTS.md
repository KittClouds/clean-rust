# Project ÆON `C1-00`–`C1-04` (`aeon-c1-a001`) — Results Report

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` / `aeon-c1-a001`
- **Charter Pin (Workbench R02):** `owner-go-aeon-c1-a001-survive-or-die-v01` (`r-orraenix-8a85620ab4c0bd7b1b2823147139a4934081a06cfb7baf883a1eb7ee548aced7`, `21,219` B, SHA-256 `95307659444be1f3a47540ae83a9625b1ca9a130a4a65e196af5399237bb3020`)
- **Authority / Qualification:** `proposed` / **`HOLD`** (AI-only self-audit; no human adjudication or independent re-audit)
- **Toolchain & Build Lock:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks **ON**, `-collection:kitsune="C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"`
- **Binary (Drive `G:` mounted):** `G:/aeon-c1-target/aeon_c1_a001_cli.exe` (`546,816` B, SHA-256 `c61d6a8e14f8d4966cfda7ba03e722be6e409ceeeb5ae789b74e37b5ba996019`)
- **Timing Sidecar (`RUN-01`):** `62,451 µs` total (`G2: 17,178 µs`, `G3: 32,785 µs`, `G4/G5: 796 µs`, `G6: 1,695 µs`, `G7: 9,997 µs`; `RUN-02: 81,964 µs`)

## 1. Survive-or-Die Gate Summary (`AE1-G0`–`AE1-G8`)

| Gate | Requirement | Measured Result | Status |
|---|---|---|---|
| `AE1-G0` | Frozen custody intact (`cbwa-v2`, `mnemosyne-bc01`, siblings, `orraea-eyes`, `rust`/`rust-native`/`systems`) | Verified pre-flight and post-flight (see `AEON-C1-A001-NEGATIVE-RESULTS.md` & manifest check) | PASS |
| `AE1-G1` | Zero floats, zero bright-Eye imports, ABI asserts | `Eye_Card_32 = 32 B (#align(32))`, `Experiment_Program_Hdr_64 = 64 B (#align(64))`, `Aeon_Core_State = 896 B (<= 16,384 B)`, `0` float types, `0` bright-Eye imports | PASS |
| `AE1-G2` | Lucky Liar `1,024`-seed kill + `512,000`-ep Sentinel | Unguarded `6,030` deaths (`-782,628`) vs Touch-Gated `0` (`-412,386`); `Sentinel_VFuture` `0` deaths, wins `5_Delayed_Coward` & `5`-regime grand total with fewer audits (`8,379` vs `11,022`), `3/8` exact | PASS |
| `AE1-G3` | Exhaustive `6,530` Sturmian clocks | `s=1/2/6`: `0 / 1,922 / 2,840` (`== gcd(s,q)>1`); fixed `(2,3)` LCM `150` fails (`(1,6,0)` witness); interleaving `s=2/6`: `0 / 0`; Fine–Wilf `{58:6, 59:2, 60:0, 61:0, 62:0}`; 1-bit-flip exact `6,530` vs majority `0` | PASS |
| `AE1-G4` | Law II containment, Paired Stillness, Joint IDTC | Uncontained returns `.Refuse_Uncertified_Instrument` (`0` misses, `0` breaks); contained `1` sandbox probe (`0` live damage); Paired Stillness splits `(1,1)` vs `(0,1)`; IDTC `0` cliff deaths, `0` window misses, `64/64` `mod-3` locks (`0b111`), `18,962` wait ticks counted | PASS |
| `AE1-G5` | Dual `pi_t*(H)=(H-9)/H` + scarcity shock | `5/8, 55/64, 151/160, 631/640`; `shock_x8 = [0, 1776, 2272, 2416]` (`0.0 / +222.0 / +284.0 / +302.0`) | PASS |
| `AE1-G6` | Exp 1–4 (`Library of One Bit`) | Exp 1 `5_SlotAware_M6` wins Stat (`313,912`) & Drift (`299,498`) with `0` breaches vs `1,942/1,949`; Exp 2 `DepCone_Localized_RJ_3Ch` `12,480` (`195.0/195`, `0/0/0` losses, `832` replays = `13.0` mean, `-69.0%`), density `20` vs `14`, non-oracle `Delta_R1A=0`; Exp 3 `ColdPaged_M5_80B` wins `C_Mixed` (`126,208`), `D_PinBetrayalR3` (`185,984`), grand (`564,608`); Exp 4 `Consq_1Bit` `0` deaths (`486,884`) vs `Recon_8Bit` `2,093` deaths (`281,770`) | PASS |
| `AE1-G7` | Separate child-process `Cold-H` + 8 bets | `abi=0x00020500`, `records=3`, `inc 1->2`, `reopen_payload_bytes=0`, `reopen_payload_sha_checks=0`, `max_live_handles=0`, `dormant=true`, `cold_m5=true`, `gvr=true`, `corrupt_frame_rejected=true` (exits `0/0/0`, digest `3964160acbd069c68f818e1b6ee508c9762c4bfbd04277194ed73824db02df9a`) | PASS |
| `AE1-G8` | Unit tests, leaks, warm allocs, determinism | `6/6` tests in `37.4209ms`, `leaks=0`, `bad_frees=0`, `warm_allocs=0`, `warm_frees=0` (`256` cycles, `sink=1536`), `RECEIPT_MATCH=True`, `BETS_LEDGER_MATCH=True` | PASS |

## 2. Detailed Experimental Tables

### 2.1 `The Sentinel` 5-Regime Crucible (`512` seeds × `200` eps × `5` = `512,000` eps, `0` deaths across all arms)

| Regime | `Always_Dark` | `Online_NoAudit` | `Sentinel_Stop4` (aud / sw) | `Sentinel_VFuture` (aud / sw) |
|---|---:|---:|---:|---:|
| `1_Stationary_50` | `-928` | `204,220` | `191,932` (`2,048` / `0`) | `195,178` (`1,507` / `0`) |
| `2_OneSided_Coward80` | `1,520` | `-11,790` | `39,216` (`2,467` / `286`) | `49,947` (`1,571` / `372`) |
| `3_Full_Coward100` | `-1,456` | `-153,250` | `28,305` (`2,327` / `384`) | `26,329` (`1,448` / `458`) |
| `4_Genuine_Hazard80` | `-338,672` | `-6,870` | `-19,158` (`2,048` / `0`) | `-18,960` (`2,015` / `0`) |
| `5_Delayed_Coward` | `-97,616` | `-7,660` | `-16,130` (`2,132` / `29`) | `19,411` (`1,838` / `308`) |
| **Grand Total** | **`-437,152`** | **`24,650`** | **`224,165` (`11,022` / `699`)** | **`271,905` (`8,379` / `1,138`)** |

*Parameter transparency:* `Sentinel_VFuture` switches on `fp_caught >= 1` with cadence backoff `16 -> 28 -> 40` (never `∞` while `T_rem >= 12`), whereas `Sentinel_Stop4` switches on `fp_caught >= 2` and stops permanently after `clean_run >= 4`. Exact `3/8` break-even checked in integers (`!(8*3 > 3*8) && (8*4 > 3*8) && (10*3 - 6*5 == 0)`).

### 2.2 `AE1-G6` Memory & Selective Forgetting Experiments

- **Exp 1 (`RAM=1,408 B`, Fair-Start `45`, `256 × 16`):**
  - Stationary: `[268192, 109058, 295030, 304804, 313912]` (`DropGVR` viols `1,942`, `SlotAware_M6` viols `0`)
  - Drifting: `[256504, 85397, 266987, 274790, 299498]` (`DropGVR` viols `1,949`, `SlotAware_M6` viols `0`)
- **Exp 2 (`64` perms):** `Batch_Singleton` lost `23/64` (`35.9%`) Last-Match; `ActOnly` lost `64/64` (`100%`) Keystones; `Full_Seq_3Ch` ran `2,688` replays (`42.0` mean); `DepCone_Localized_RJ_3Ch` kept `12,480` (`195.0/195`, `0/0/0` losses) in `832` replays (`13.0` mean, `-69.0%`). Byte-density cross-multiplication: `20` vs `14`. Non-oracle `Delta_R1A == 0`.
- **Exp 3 (`64 × 6 × 8` Sturmian clocks, `C_page=6`, `6,272` cold page loads):**
  - `A_Stat8`: `[215040, 61440, 124320, 211968]`
  - `B_Drift8`: `[0, 61440, 58880, 40448]`
  - `C_Mixed44`: `[107520, 61440, 114110, 126208]`
  - `D_PinBetrayalR3`: `[182784, 61440, 122340, 185984]`
  - **Grand:** `[505344, 245760, 419650, 564608]` (`[M3_64B, M5_64B, Hot_4Slot_96B, ColdPaged_M5_80B]`)
- **Exp 4 (`51,200` eps, `4%` lethal anomaly):**
  - `Reconstructive_8Bit`: Hamming `1,409,969`, deaths `2,093`, net `281,770`
  - `Consequential_1Bit`: Hamming `1,613,032`, deaths `0`, net `486,884` (`+72.8%`)

## 3. Pre-Registered Bets (`AEON-C1-A001-BETS-LEDGER.json`)

- `AE-Bet-01`..`AE-Bet-07`: **`SUPPORTED`**
- `AE-Bet-08` (**Long Camp Scope Boundary Honesty**): **`BOUNDED_MIXED`** (pre-registered scope boundary; `C1-06` invention and Camp II transplantation remain open; `scientific_qualification` remains **`HOLD`**).
