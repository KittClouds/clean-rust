# Project ARACHNE `a001` — Results Summary (`AR1-G0`–`AR1-G9`)

- **Campaign / Target:** `ginger-kitsune-odin-lab-v01` / `arachne-a001` (`proposed` / `HOLD`)
- **Binary:** `G:/arachne-target/arachne_a001_cli.exe` (`521728` B, SHA-256 `f65d9fa3019bb4a7cb0eb5e124d63967f44a448f9169949f1a6cb02c8b258893`)
- **Core Footprint:** `Arachne_Core_State = 4608 B`, shared `Plastic_Edge_32 = 32 B` (`#align(32)`), `Rim_Portal_16 = 16 B`, `Pareto_Label_8 = 8 B`
- **Combined `SYZYGY + ARACHNE` Core:** `5,504 + 4,608 = 10,112 B` (`9.88 KiB << 32 KiB`)
- **Build & Test:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks ON, `6/6` tests PASS, `0` leaks, `0` bad frees, `warm_allocs_256 = 0`.
- **Custody (`AR1-G0`):** `cbwa-v2` `28/28`, `mnemosyne-bc01` `45/45` src + `42/42` art, `nullarbor` `6/6`, `exuvia` `2/2`, `praxis` `a001`, `phase-warper` `a001`, `syzygy` `a001` (`fb1c275a62a8…`), `ocellus_abi` intact, `rust`/`rust-native` clean.

## Key Gates
- `AR1-G2` Wavefront: `kind_violations=0`, `c_phys_mutations=0`, `bwd_retreat_pops=0`, `r_t=6` witness OK, `1,000` tight-horizon graphs: single-label lex **`946`** false exclusions vs Slot-0 Pareto-4 **`0`**.
- `AR1-G3` Movement: `deg=24 -> h_t=4`, Toxic detour & Civilization Hub & betrayal reset (`clean_passes -> 0`) all PASS; `well_floor(3)=1`; `AS-C4` Velvet Rut `3 -> 11`; `128`-node grid `95` updates, `0` mismatches, **`6.20%`** mean vertex touch; `AS-C2` `B_wave=16`: `16` repaired / `5` `NAV_UNRESOLVED`.
- `AR1-G4`/`AR1-G5` `AS-C3` & `AS-C1`: `r_t=5, 1 piton` refused, `r_t=5, 2 pitons` expendable, `r_t=6, 1 piton` sustainable, unstable/loud refused, `obligation_pins=2`; `AS-C1` clipped unresolved / unfolded nontrivial / in-chart trivial all PASS.
- `AR1-G7` Child-Process `Cold-H`: `abi=0x00020500`, `portals=1`, `obligation_pins_preserved=2`, `reopen_payload_bytes=0`, `max_live_handles=0`, `corrupt_frame_rejected=True`.

## 5-Arm Joint `ARACHNE × SYZYGY` Crucible (`24` Seeds × `120` Rooms = `2,880` Rooms)
| Arm | Solved | Trips | Billed Cost | Net Utility |
|---|---:|---:|---:|---:|
| `1_Static_Baseline` | 720 | 0 | 12240 | -3600 |
| `2_ARACHNE_Only` | 2160 | 0 | 9144 | +16776 |
| `3_SYZYGY_Only` | 1368 | 0 | 12240 | +4176 |
| `4_Joint_NoPhysSilk` | 2088 | 0 | 6264 | +18792 |
| `5_ARACHNE_x_SYZYGY_Full` | 2808 | 0 | 9144 | +24552 |

- Isolated dividends: `Phys_Silk = +5760`, `SYZYGY = +7776`, `ARACHNE = +20376`.

## Timing Sidecar (Isolated Integer ns)
`ar1_g2_wavefront_ns=4522800`, `ar1_g3_movement_ns=1535400`, `ar1_g4_g5_silk_rim_ns=0`, `ar1_g6_joint_ns=52500`, `cold_h_write_verify_corrupt_ns=19288900`.
