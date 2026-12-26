# Enthusiastic Seeker of Novelty — `NOVELTY-CHASSIS-a001` Consolidated Engineering & Scientific Report

- **Designation:** `Enthusiastic Seeker of Novelty` (disposable fixtures; `is_canonical_birth: false`)
- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `novelty-chassis-a001` (`a001`)
- **Authority / Qualification / Review:** `proposed` / **`HOLD`** / `ai_only_self_audit`
- **Compiler Lock:** `C:\Tools\Odin\dev-2026-12\odin.exe version dev-2026-12-nightly:709b1cf`
- **Custody Diff:** **`433 / 433` donor `.odin` files SHA-256 verified unchanged** (`added=0, removed=0, changed=0`)
- **Ocellus ABI Slots Added:** **`0`** (binds all 11 existing `ocellus_abi_v2` slots `0..10` via unified `Sensory_Gateway` + `novelty_wave2_eyes.dll`)

## 1. Stop Gates (`7 / 7` PASS) & Bindings (`36 / 36` Verified)
- **G1 (`PASS`):** `36 / 36` real donor bindings (`4` fixed services + `21` non-Ocelli sockets + `11` eye families) verified across all 5 probes (`nontrivial`, `paired changed`, `reproducible`, `observed bytes > 0`, `corruption refusal`), **`5 / 5`** challenger substitution switches (`Boundary`, `Synapse`, `Attention`, `Glasswing`, `HOLO`), and all **4** `Quantum_Mind` 64 B Belnap verdicts (`[5,1,2,3]` / `[3,2,2,2]`).
- **G2 (`PASS`):** `warm_allocs = 0` under `mem.Tracking_Allocator` during live Orchard hot path.
- **G3 (`PASS`):** `29` switch & pair tests (all 22 sockets `off↔shadow↔live` + ceiling refusals on `PRISM`/`BOLMO-ZF` + `AUTH_STRUCTURAL` refusal + all 7 noncommuting parent/child pairs + budget exhaustion refusal).
- **G4 (`PASS`):** All 6 crash injection boundaries leave organism drained with `double_commits = 0`; shadow live-trajectory parity bit-exact; `dormant_bytes = 0`, `dream_roots_minted = 0`, `ledger_violations = 0`; bounded pending queue (`CAP=16`) overflow visibly refused.
- **G5 (`PASS`):** Exclusive Win32 OS file lock (`CreateFileW` + `LockFileEx`), atomic head CAS (`MoveFileExW`), duplicate-genesis refusal, monotone incarnation fencing, fork isolation (`can_commit=false`, `external_actions=false`), append-only rollback preserving abandoned branch.
- **G6 (`PASS`):** Isolated `PROTEUS` (`32/32` vs `no_edit=16, random=17, fixed=16`) & `ONEIROS` (`dream_roots=0`, `promoted_to_canon=false`, `search=12, verify=8, restore=4`).
- **G7 (`PASS`):** Fresh 128-seed holdout (`30000..30127`): `novelty_full` beats all comparators & every leave-one-faculty-out ablation, `2,048/2,048` uninformative abstentions, `2,048/2,048` echo roots blocked.
- **Cold-H `0x00020500` (Fresh OS Child Processes):** `H0`, `H1`, `H32` whole-organism (`4,864 B` -> `77` records, `13,708 B` archive) restore `match=true` (`inc_w=0, inc_r=1`, `reopen_bytes=0, sha_checks=0, handles=0`, `spend=2908 -> 2932 -> 3712`); `wrong_schema`, `stale_writer`, `partial_commit`, and `byteflip` all refused.
- **Hygiene & Unit Tests:** `do_hits=0`, `core_float_hits=0`; `4/4` `odin test` passed in `20.99 ms`; double-run determinism bit-identical across all 6 output files (`receipt_sha256=44619c1bde598d64...`).

## 2. Orchard of Returning Doors — Fresh Holdout (`128` Seeds, `30000..30127`)

| Policy / Ablation | Total Exits (Mean/240) | `p10 / p50 / p90` | `Novelty - Pol` (95% CI) | W / T / L | Uninf Abstain | Switch / Re-Entry Err | Spend |
| --- | ---: | :---: | ---: | :---: | ---: | :---: | ---: |
| `novelty_full` | `27602` (`215.64`) | `213 / 216 / 218` | `+0.00 ± 0.00` | `0/128/0` | `2048/2048` | `851` / `752` | `806392` |
| `ablate_aether_holo` | `27447` (`214.43`) | `211 / 215 / 217` | `+1.21 ± 0.19` | `90/38/0` | `2048/2048` | `851` / `751` | `708172` |
| `delay_4counter` | `23448` (`183.19`) | `180 / 183 / 187` | `+32.45 ± 0.61` | `128/0/0` | `0/2048` | `1817` / `1591` | `32768` |
| `ablate_reality_sigma` | `23346` (`182.39`) | `179 / 182 / 186` | `+33.25 ± 0.55` | `128/0/0` | `2048/2048` | `1830` / `1300` | `756736` |
| `ablate_chronospindle` | `20063` (`156.74`) | `150 / 157 / 163` | `+58.90 ± 1.08` | `128/0/0` | `2048/2048` | `626` / `477` | `798636` |
| `ablate_credit` | `17535` (`136.99`) | `125 / 137 / 149` | `+78.65 ± 1.68` | `128/0/0` | `2048/2048` | `996` / `745` | `764416` |
| `raw_cue` | `15473` (`120.88`) | `111 / 120 / 131` | `+94.76 ± 1.34` | `128/0/0` | `0/2048` | `1010` / `951` | `32768` |
| `blind_replay` | `15264` (`119.25`) | `109 / 120 / 129` | `+96.39 ± 1.29` | `128/0/0` | `0/2048` | `959` / `1013` | `32768` |
| `ablate_phase_warper` | `14889` (`116.32`) | `116 / 116 / 117` | `+99.32 ± 0.32` | `128/0/0` | `2048/2048` | `0` / `0` | `791368` |
| `always_abstain` | `0` (`0.00`) | `0 / 0 / 0` | `+215.64 ± 0.35` | `128/0/0` | `2048/2048` | `0` / `0` | `32768` |

## 3. Memory & Resource Footprint (No Invented 100 KiB Ceiling)
- Static ROM (`22` sockets): `40592` B | Active (Stage 7): `7808` B | Sleeping: `0` B | Scratch: `3200` B | Stack (`sizeof(Nov_Organism)`): `4864` B | Queues (`pending + intent_ring`): `3344` B | Cold-H Archive (actual): `13,708` B.

## 4. Negative Results & Preserved Broken Versions
See [NOV-A001-NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/novelty/attempts/a001/NOV-A001-NEGATIVE-RESULTS.md) for full details of `v0_bug1`, `v1_bug2_3`, `v2_interference` (retired seeds `20000..20127`), and v3 economic spend trade-offs.
