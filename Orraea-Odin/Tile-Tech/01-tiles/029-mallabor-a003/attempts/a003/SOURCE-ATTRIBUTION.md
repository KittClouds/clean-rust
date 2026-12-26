# `MALLABOR-a003` · Source Attribution & Custody Disclosure

* **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `mallabor-a003`
* **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
* **Passing Gates on Behavioral Outcomes:** `NONE` (only `ML3-G0`–`ML3-G4` engineering/custody/parity gates)

## 1. Explicit Shared-Machinery Disclosure (`CONTRAD_ECHO`)

* **`CONTRAD_ECHO`** (echoing `Ω0` internal delta contradictions into the next tick's Phase-1 `Omega_Seam_Frame_64.signal_word` for `Ω2` Jester Shock Echo reception) is **common inherited Omega-native engineering machinery shared with `victy`** (`Orraea-Odin/victy/backplane/backplane.odin:54,96`).
* In **Block B0**, `Uni` executes its **exact frozen `uni/backplane/uni_step`** (without `CONTRAD_ECHO`) and `Victy` executes its **exact frozen `victy/backplane/victy_step`** (with `CONTRAD_ECHO`), preserving 1:1 parity against `mallabor`, `mallabor-a002`, and `frozen-python/`.
* In **Blocks B1–B4**, the instrumented `mallabor-a003` Omega runner (`src/ml3_omega.odin`) layers `CONTRAD_ECHO` telemetry (`bells_raw -> bells_bus -> bells_recv -> bells_alarm`) and scaled `Ω1` signals (`sig_mem_scaled = 1 if mem_used >= 14 else 0`, `sig_yield_scaled = 1 if wait_streak >= 2 else 0`) strictly over the frozen `uni/` tile procedures (`w0_propose`, `w1_propose`, `w2_propose`, `w3_propose`) without modifying a single byte in `uni/` or `victy/`.
* **Strict Quarantine:** All learned states, Childhood Capsules, knob sweeps, bell trajectories, and `X8` runs inside `mallabor-a003` are strictly quarantined from `mallabor`, `fang-of-victory`, `uni`, `victy`, `frozen-python`, and `prism`.

## 2. Predecessor Read-Only Custody Anchors (Verified Pre-Run & Post-Run, `bad = 0`)

| Locked Package | Tracked Files | Manifest Key | Pre / Post Status |
| --- | ---: | --- | --- |
| `Orraea-Odin/mallabor/` (Immortal Original Seeker) | `10/10` | `source_files` | `10/10 OK` (unchanged) |
| `Orraea-Odin/mallabor-a002/` (`ml2` / Fang baseline) | `9/9` | `source_files` | `9/9 OK` (unchanged) |
| `Orraea-Odin/fang-of-victory/` (Immortal Original Fang) | `15/15` | `files` | `15/15 OK` (unchanged) |
| `Orraea-Odin/uni/` (`uni-tiled-seeker-a001`) | `8/8` | `files` | `8/8 OK` (unchanged) |
| `Orraea-Odin/victy/` (`victy-tiled-fang-a001`) | `8/8` | `files` | `8/8 OK` (unchanged) |
| `Orraea-Odin/frozen-python/` (source + `+R` mirrors) | `45/45` | `files` | `45/45 OK` (invoked with `python -I -B`) |
| `Orraea-Odin/frozen-python/` (artifacts) | `6/6` | `files` | `6/6 OK` (unchanged) |
| `Orraea-Odin/prism/` (read-only observer in B5) | `17/17` | `files` | `17/17 OK` (`live_mutations == 0`) |

* **Immutable Mother Anchor SHA-256:** `e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8` (`policy_id = 0x4D4C_0001`), verified bit-identical pre-tick and post-tick across all `1,099,776` episodes (`mother_bad = 0`).
* **Cold-H Capsule Digest (`0x00020500`, `D_ESH`):** `c09e55a550b36ca6a2792b0af1eda0909c23fed1f4ced63fa47dc3fd55be58a5`.
* **External Observer Boundary (`Block B5`):** `prism/src` ran strictly read-only outside `Uni` (`live_mutations == 0`, pre/post `Uni_Organism` byte-hash identical on `49,152 / 49,152` probe records).
* **Isolated Descendant Boundary (`Block B6B`):** `X8` (`G2` plastic floor) ran strictly on an isolated virgin descendant (`flags` bit 3 `ML3_FLAG_X8_ISOLATED = 1` on `4,096 / 4,096` records), zero shared state with Blocks `B0–B5`.
* **Zero Forbidden Imports / Writes:** `float_hits = 0`, `do_hits = 0`, `bright_eye_hits = 0`, `sigma_imports = 0`, `ocellus_slots = 0`, zero writes to `G:`, zero git commits/pushes.
