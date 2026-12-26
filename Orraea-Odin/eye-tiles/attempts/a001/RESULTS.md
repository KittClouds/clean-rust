# ORRÆA Eye Tiles (`eye-tiles-a001`) — All 11 Eyes in Standard Standalone Tile Format

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `eye-tiles-a001` (`a001`)
- **Authority / Qualification / Review:** `proposed` / **`HOLD`** / `ai_only_self_audit`
- **Donor Integrity:** **`210 / 210` `.odin` files under `orraea-eyes/` SHA-256 verified unchanged** (`added=0, removed=0, changed=0`)
- **Ocellus ABI Slots Added:** **`0`** (binds existing `ocellus_abi_v2` slots `0..10`)

## Standardized Format (All 11 Tiles)
Each tile under `Orraea-Odin/eye-tiles/<slug>/` provides:
- `src/<pfx>_types.odin`: `#align(64)` `<Pfx>_{Mother,Receipt,State}_64` (`#assert(size_of == 64)`, `0` floats, `0` `do`).
- `src/<pfx>_cold_h.odin`: `cbwa-v2` + `mnemosyne-bc01` Cold-H (`abi=0x00020500`, `H=0/1/32` write/verify with `reopen_bytes=0 sha_checks=0 handles=0`, `3/3` tamper refusals, `H=32` byte-flip `exit=4`).
- `src/<pfx>_tile.odin` & `src/<pfx>_test.odin`: real donor execution (`0` stubs/mocks; `0` wrapper `do` hits) + `Ocellus_Receipt` (`64 B`, exact `Ocellus_Kind = 0..10`) verification + fail-closed refusals.
- `cli_a001/main.odin` & `build-a001.ps1`: deterministic `<PFX>-A001-RECEIPT.json` (double-run identical SHA-256, zero timings) + separated `<PFX>-A001-BENCH.csv`.

## Tile Inventory (Wave 1 `0..6` + Wave 2 `7..10`)

| Slot | Wave | Directory | `Ocellus_Kind` | Executable (Bytes & SHA-256) | Receipt SHA-256 | Contract |
| ---: | --- | --- | --- | --- | --- | --- |
| `0` | Wave 1 | [`eye_00_folded_motion`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_00_folded_motion) | `Folded_Motion` | `537600` B (`05744126b744...`) | `ed9765007fa9...` | `abi=0x00020500`, `ocellus_slots_added=0` |
| `1` | Wave 1 | [`eye_01_horizon_scale`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_01_horizon_scale) | `Horizon_Scale` | `554496` B (`1eb280d4bfee...`) | `c11b305a9ed6...` | `abi=0x00020500`, `ocellus_slots_added=0` |
| `2` | Wave 1 | [`eye_02_wavefront_art`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_02_wavefront_art) | `Wavefront_Art` | `634368` B (`38d7655c03d9...`) | `adb00bd3f047...` | `abi=0x00020500`, `ocellus_slots_added=0` |
| `3` | Wave 1 | [`eye_03_blind_scout`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_03_blind_scout) | `Blind_Scout` | `521216` B (`5bdcc9e8c00d...`) | `56098db530fa...` | `abi=0x00020500`, `ocellus_slots_added=0` |
| `4` | Wave 1 | [`eye_04_dialectic`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_04_dialectic) | `Dialectic` | `543232` B (`4855b28f1927...`) | `28534afcdd97...` | `abi=0x00020500`, `ocellus_slots_added=0` |
| `5` | Wave 1 | [`eye_05_fiber_time`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_05_fiber_time) | `Fiber_Time` | `557056` B (`0a0944bff187...`) | `327807c7cfb8...` | `abi=0x00020500`, `ocellus_slots_added=0` |
| `6` | Wave 1 | [`eye_06_physical_page`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_06_physical_page) | `Physical_Page` | `573440` B (`a247172e5d8b...`) | `8d2daf9fcf66...` | `abi=0x00020500`, `ocellus_slots_added=0` |
| `7` | Wave 2 | [`eye_07_bionic_chronos`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_07_bionic_chronos) | `Bionic_Chronos` | `535552` B (`b2d1f30ae524...`) | `c8b4949d973e...` | `abi=0x00020500`, `ocellus_slots_added=0` |
| `8` | Wave 2 | [`eye_08_bionic_penumbra`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_08_bionic_penumbra) | `Bionic_Penumbra` | `609280` B (`5c078e79b212...`) | `d7bda9ca16c5...` | `abi=0x00020500`, `ocellus_slots_added=0` |
| `9` | Wave 2 | [`eye_09_bionic_metasurface`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_09_bionic_metasurface) | `Bionic_Metasurface` | `544768` B (`3f52a8ab671c...`) | `65522988c583...` | `abi=0x00020500`, `ocellus_slots_added=0` |
| `10` | Wave 2 | [`eye_10_quantum_mind`](file:///C:/code land/clean-rust/Orraea-Odin/eye-tiles/eye_10_quantum_mind) | `Quantum_Mind` | `574976` B (`1cee6bc7e6f6...`) | `6d18b4237d02...` | `abi=0x00020500`, `ocellus_slots_added=0` |

## Wave 2 Live Highlights
- **Slot 7 `Bionic_Chronos` (`eye_07_bionic_chronos`):** Runs live `RSTDP_Reflex` (`rstdp_step`: donor 80-ep loop `20/20` + single-step `+1 -> w[0][0]=41`, `-1 -> w[0][0]=39`), `Jeffress_2D`, `separate_looming_targets`, DVS HDR `1x..10000x`, stale/`+/-Inf` refusal.
- **Slot 8 `Bionic_Penumbra` (`eye_08_bionic_penumbra`):** Silver Penumbra Eye (`copy_wheel_ocellus` `src` + `v2`): CRT-BM (`denom=2` & `10^15`-scale `denom=7`), `steal_coupled_2ch_block_law` (`4/4`), Prony order 2 & 4 (`0/20` noise FP), Mealy homing (`len=1`), Minimax Feint DP (`36/20/4`), `+/-Inf` refusal.
- **Slot 9 `Bionic_Metasurface` (`eye_09_bionic_metasurface`):** Compiles demand-driven 2-plane bit-sliced ternary apertures (`#simd[4]i64`: `64 == 64 == 64` fog/dead canceled) + Multi-Operator Fused Spell Bank (`eval_fused_spell` under `+50,000` fog: `w53 61==61`, `lap2d -198==-198`, `haar 85==85`) + FWHT + Paley QR (`p=11,19,23,31`) + `Z[i]` null beamformer (`12/12`) + foveal zoom (`2/2` in `18` shots).
- **Slot 10 `Quantum_Mind` (`eye_10_quantum_mind`):** Emits all 4 `64 B` 4-valued Belnap contextuality/signaling triage verdicts (`ocellus=10`, `identity=1`): `.Impossible_Tapestry_Certified` (`belnap=3`), `.Causal_Disturbance_Or_Drift` (`belnap=2`), `.Observer_Disturbance_Signaling` (`belnap=2`), `.Hidden_History_Stratified` (`belnap=2`), plus Clifford/Stabilizer (`25/25`) & hybrid 12-ctx partition.

## Honest Caveats & Non-Claims
- Donor `orraea-eyes/` files were wrapped read-only without edits (`210/210` unchanged). `eye_03_blind_scout` wraps `dark_ocellus` (projection adapter `Dark_Evidence_64 -> Ocellus_Receipt`, not the eBCH/void solver in `exuvia`).
- Wrapper `types`/`cold_h` files are `0` floats and `0` `do` across all 11 tiles; wrapper `tile` files are `0` `do` across all 11 tiles (nonzero `tile` float hits strictly reflect calling donor procs that take `f64`). Wave 2 `cold_h` imports `orraea-eyes/wave2_bedrock/{cbwa-v2,mnemosyne-bc01,kitsune-fst}/src` so Odin canonicalizes nested donor imports (verified bit-identical to root copies; those frozen bedrock deps retain legacy `do` statements).
- Wave 1 `BENCH.csv` even-count timing loops XOR-cancel `sink` to `0` (receipts unaffected). Wave 2 donor `.odin` files have `0` code `do` hits (comment-only mentions only). Qualification remains **`HOLD`**.
