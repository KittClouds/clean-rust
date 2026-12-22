# Project PRAXIS `a001` — Results Summary (`PR1-G0`–`PR1-G9`)

- **Campaign / Target:** `ginger-kitsune-odin-lab-v01` / `praxis-a001`
- **Authority / Qualification:** `proposed` / `HOLD`
- **Architecture:** Standalone System 1.5 (`DECIDE · ACCUMULATE · GOVERN`), zero bright shutters, zero floats on logic paths
- **Core Footprint:** `Praxis_Core_State = 7296 B` (`<= 32,768 B`), `Belnap_Guard_256 = 64 B`, `S15_Playbook_128 = 128 B`, `Metabolic_Sketch = 16 B`
- **Binary:** `G:/praxis-target/praxis_a001_cli.exe` (`557568` B, SHA-256 `48445fd45f37a33f1d10298c88a1936f3ba2c0f320b47fdc14521b9f429a3f1b`)
- **Drive Status:** `C:` / `D:` / `G:` all mounted during this run (`G:\praxis-target\`).
- **Build & Test:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks ON, **`8/8` tests in `38.1146 ms`**, `0` leaks, `0` bad frees, **`warm_allocs_256 = 0`**.

## Gate Summary

| Gate | Status | Key Measured Evidence |
|---|---|---|
| `PR1-G0` | PASS | `cbwa-v2` `28/28` (`25b79012fca7…`), `mnemosyne-bc01` `45/45` src + `42/42` art, `nullarbor` `6/6`, `exuvia` `2/2`, `ocellus_abi` `7b82d1728c72…`, `rust`/`rust-native` clean (`0` tracked mods in `systems/`; 4 pre-existing 2026-12-15 untracked files untouched) |
| `PR1-G1` | PASS | `0` bright-Ocelli imports, `0` float types, `core = 7296 B <= 32 KiB`, exact `#assert` struct sizes & 64 B alignments |
| `PR1-G2` | PASS | `8` pathological (`max_nodes=51`) + `4,000` random perms (`max_nodes=3`), `0` mismatches, `S_256` `0` mismatches, `sort_leak=0`, `coupling_leak=0` |
| `PR1-G3` | PASS | 3-var parity `128/256` exact (`0` errors), `EC^2` picked bit `2` (`1024/1024`), partial-obs `0` false admits, `0` sibling poisoning |
| `PR1-G4` | PASS | Two-Shelf `0` Catalyst online tax, 2-gen `+45/+45`, dual-redundancy evicted `1` -> survivor `+90`, gestation protected, `0/500` credit violations |
| `PR1-G5` | PASS | `D0` `8/5` cliff blocked, `D1` blocked phys (`1`) + temp (`1`, `40 < 52`) -> chose id `3`, `D2` bit `2`, `DF01` trace violations `0` |
| `PR1-G6` | PASS | Backdate & scar-phys-auth rejected (`0` stale resurrections), 2-hop absorption net savings `+1022` (`338` vs `1360`), Winter backoff `5 -> 0`, tombstones `26 -> 58` (`15` blocked), `4` constitutional blocks |
| `PR1-G7` | PASS | `PRAXIS_Full` wins grand total (`32633`, `0` trips) vs all rivals; separate child-process `Cold-H` write/verify/corrupt-reject exit `0/0/0`, `reopen_payload_bytes=0`, `reopen_payload_sha_checks=0`, `max_live_handles=0`, `tombstones_recovered=1`, `digest=ae70bc686013b7cbc347269b7833ac2d5825f145db65350a324cf22af70ae588` |
| `PR1-G8` | PASS | `warm_allocs_256 = 0`, `0` leaks, `0` bad frees, `RUN-01 == RUN-02` byte-identical for receipt (`253c2f75cef9694c3e684aaa1619e85e05021dc39f93298b464eb2078fc16bd8`) and bets ledger (`13af60ce853149bee10b403f02f5ca081fc188e4d819cbb7085eb1a621c2bc45`) |
| `PR1-G9` | PASS | Single `0`-mismatch manifest computed last + Workbench R02 registration (see final handoff) |

## Grand Totals & Per-Season Breakdown (3 Shuffled Permutations, 3,000 Episodes/Rival)

| Rival | Total Cost | Trips | EmptyWinter | Orchard | ShiftingQuarry | AlienVault | ReturningLabyrinth |
|---|---:|---:|---:|---:|---:|---:|---:|
| `PRAXIS_Full` | **32633** | 0 | 9704 | 4365 | 10992 | 3822 | 3750 |
| `PRAXIS_NoEcology` (ablation) | 32797 | 0 | 9704 | 4365 | 10992 | 3822 | 3914 |
| `PRAXIS_R0` | 40478 | 0 | 9704 | 8160 | 10992 | 3822 | 7800 |
| `The_Artisan` | 58950 | 0 | 9600 | 12150 | **10800** | 14400 | 12000 |
| `Census_Incumbent` | 65160 | 0 | 10800 | 12180 | 13200 | 16800 | 12180 |
| `Census_FromScratch` | 70560 | 0 | 10800 | 12180 | 13200 | 16800 | 12180 |
| `The_Hoarder` | 351624 | 0 | 82700 | 59074 | 74230 | 70000 | 65620 |

## Bets Summary

- `PR-Bet-01`–`PR-Bet-07`: **`SUPPORTED`** (`7/8`)
- `PR-Bet-08`: **`BOUNDED_MIXED`** (`1/8` — `PRAXIS_Full` wins grand total at `0` trips across all 3 permutations; `The_Artisan` honestly wins `ShiftingQuarry` `10,800` vs `10,992`)

## Timing Sidecar (Isolated From Deterministic Receipts)

- `pr1_g2_canonical_ns`: `6802400` (`6.80 ms`)
- `pr1_g3_guard_ns`: `12000`
- `pr1_g4_shelves_ns`: `182700`
- `pr1_g5_decide_compile_ns`: `5900`
- `pr1_g6_anamnesis_govern_ns`: `300`
- `cold_h_write_verify_corrupt_ns`: `7159100` (`7.16 ms`)
- `pr1_g7_crucible_3perms_ns`: `149400`
