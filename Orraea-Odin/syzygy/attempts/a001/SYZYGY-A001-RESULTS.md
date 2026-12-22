# Project SYZYGY `a001` — Results Summary (`SYZ1-G0`–`SYZ1-G9`)

- **Campaign / Target:** `ginger-kitsune-odin-lab-v01` / `syzygy-a001` (`proposed` / `HOLD`)
- **Binary:** `G:/syzygy-target/syzygy_a001_cli.exe` (`540160` B, SHA-256 `71fb2d18cc4e12470a87b69a1ece829762c3dc5118366dc3ea7b40fbfbd864d5`)
- **Core Footprint:** `Syzygy_Core_State = 5504 B`, shared `Plastic_Edge_32 = 32 B` (`#align(32)`)
- **Build & Test:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks ON, `6/6` tests PASS, `0` leaks, `0` bad frees, `warm_allocs_256 = 0`.
- **Custody (`SYZ1-G0`):** `cbwa-v2` `28/28`, `mnemosyne-bc01` `45/45` src + `42/42` art, `nullarbor` `6/6`, `exuvia` `2/2`, `praxis` `a001`, `phase-warper` `a001`, `ocellus_abi` intact, `rust`/`rust-native` clean.

## Key Gates
- `SYZ1-G2` Sync: `d=18` `E=-42`, `M=46`; unfloored picked `62`, floored `u128 (M>=8)` picked **`18`**; Belnap `M=38`, `n_cont=4`; `20`-tick echo `witness=1`, `pe_writes=1`; lag-0 blocked; `Sigma^T` read-only.
- `SYZ1-G3` Halting: `Period-2` tick `3` (`RING_CYCLE`), `Period-11` & `Runaway Counter` tick `3` (`THOUGHT_STALL_NO_PROGRESS` vs ring-only `6` `BUDGET_EXHAUSTED`), `4`-tick solver & `1`-tick plateau both `SETTLED` tick `4`.
- `SYZ1-G5` Echo Basin: Naive **`-240`** vs Anchored **`+336`** (exited ep `48`).
- `SYZ1-G7` Child-Process `Cold-H` Lacey Two-Axis (`pe_zeroed=True`, `reopen_payload_bytes=0`, `max_live_handles=0`, `corrupt_frame_rejected=True`):
  - `I2_Living_WBGen`: `Retention = 960/960`, `L_future = 1201/1440`
  - `I1_Frozen_WB`: `Retention = 960/960`, `L_future = 126/1440`
  - `I0_Virgin_Gen`: `Retention = 691/960`, `L_future = 1201/1440`

## 16-Arm Factorial + `2×2` Surgery (`24` Seeds × `120` Eps, `T_brake = 2`)
| Arm | `SecA_P2` | `SecB_P1` | `SecB_P2` | `Joint-4` |
|---|---|---|---|---|
| `1_Static` | 1440/1440 (100.00%) | 2536/4320 (58.70%) | 2548/4320 (58.98%) | 561/2880 (19.48%) |
| `2_Thinker_DCTM` | 1440/1440 (100.00%) | 2536/4320 (58.70%) | 2548/4320 (58.98%) | 561/2880 (19.48%) |
| `3_Rememberer_DCMM` | 1440/1440 (100.00%) | 3130/4320 (72.45%) | 3099/4320 (71.74%) | 986/2880 (34.24%) |
| `4_Rewriter_1Tick` | 1440/1440 (100.00%) | 3385/4320 (78.36%) | 3343/4320 (77.38%) | 1233/2880 (42.81%) |
| `5_Thinker_Rememberer` | 1440/1440 (100.00%) | 3398/4320 (78.66%) | 3354/4320 (77.64%) | 1242/2880 (43.12%) |
| `6_Thinker_Rewriter` | 1440/1440 (100.00%) | 3979/4320 (92.11%) | 3938/4320 (91.16%) | 2399/2880 (83.30%) |
| `7_Rememberer_Rewriter` | 1440/1440 (100.00%) | 3398/4320 (78.66%) | 3354/4320 (77.64%) | 1242/2880 (43.12%) |
| `8_FixedP_1KiB` | 1440/1440 (100.00%) | 3995/4320 (92.48%) | 2324/4320 (53.80%) | 1440/2880 (50.00%) |
| `9_Exact_GF2_Oracle` | 1440/1440 (100.00%) | 3995/4320 (92.48%) | 3953/4320 (91.50%) | 2412/2880 (83.75%) |
| `10_SYZYGY_FirstMatch` | 1440/1440 (100.00%) | 3394/4320 (78.56%) | 3036/4320 (70.28%) | 1270/2880 (44.10%) |
| `10_SYZYGY_UniqueVS` | 1440/1440 (100.00%) | 3995/4320 (92.48%) | 3953/4320 (91.50%) | 2412/2880 (83.75%) |
| `FlatPe_NoProbeShield` | 1440/1440 (100.00%) | 3523/4320 (81.55%) | 3953/4320 (91.50%) | 2021/2880 (70.17%) |
| `Surg_ZeroP` | 1440/1440 (100.00%) | 3398/4320 (78.66%) | 3354/4320 (77.64%) | 1242/2880 (43.12%) |
| `Surg_FreezeP_AfterSup` | 1440/1440 (100.00%) | 3995/4320 (92.48%) | 2324/4320 (53.80%) | 1440/2880 (50.00%) |
| `Surg_ReadOnly_NoWrite` | 1440/1440 (100.00%) | 3398/4320 (78.66%) | 3354/4320 (77.64%) | 1242/2880 (43.12%) |
| `Surg_WriteOnly_NoRead` | 702/1440 (48.75%) | 2536/4320 (58.70%) | 2548/4320 (58.98%) | 280/2880 (9.72%) |

## Timing Sidecar (Isolated Integer ns)
`syz1_g2_sync_ns=1800`, `syz1_g3_halting_ns=700`, `syz1_g5_echo_ns=3000`, `syz1_g6_factorial_ns=2853100`, `cold_h_write_extract_corrupt_ns=7800100`.
