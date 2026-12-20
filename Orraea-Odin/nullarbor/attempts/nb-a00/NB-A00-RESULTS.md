# Project Nullarbor `NB-a00` (Camp 1 · First Touch & Safe Gait) — Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `nullarbor-nb-a00`
- **Owner GO Pin:** `owner-go-nullarbor-nb-a00-camp1-first-touch-and-safe-gait-v01`
- **Status:** `completed` · **Authority:** `proposed` · **Scientific Qualification:** `HOLD`
- **Compiler:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet`, bounds checks ON, leak tracking ON)

## Gate Matrix (`NB0-G0`–`NB0-G8`)

| Gate | Status | Verified Result |
|---|---|---|
| `NB0-G0` Custody | **PASS** | `cbwa-v2` `a007` `0/28` (`0` bad); `mnemosyne-bc01` `a007` `45/45` src + `42/42` art (`0` bad); `rust/`/`rust-native/` clean |
| `NB0-G1` Blindness | **PASS** | Opaque `Blind_Handle_Id` (1 B) + `Blind_Cave_Port` callback boundary; `Hidden_Cave_World` is `@(private)` |
| `NB0-G2` Whiskering | **PASS** | `6/6` commuting flat walls, `6/6` non-commuting hinges, `1` plastic/sticky seam, `2` idempotent toggles, `0` `RADIUS_PHYSICAL` trips |
| `NB0-G3` Skew & Cutoff | **PASS** | `3` exact integer `8/5` phase-skew pockets (`80->50`, `40->25` margin tightening); accumulator halted pre-saturation (`Cutoff_Pre_Saturation_Hold`, `< C_max=8`) |
| `NB0-G4` `TwoCell` Ablation | **PASS** | `Naive_Local_Belay` tripped `3` cliffs; `Enlarged_Cone_Belay` refused `3` `TwoCell` + `1` unverified clock + `2` physical cliffs (`0` trips) |
| `NB0-G5` Wall-Following & Split | **PASS** | `25/25` safe reachable nodes mapped (`0` trips); aliased twin pocket tagged `Historical_Continuation_Divergence` via `cbwa-v2.5` `synthesize_counterexample_guard` |
| `NB0-G6` `Cold-H` Seal | **PASS** | `1` `4 KiB` chunk (`2,964 B`), `25` records, `160 B` `Sealed_Gen_Envelope (0x00020500)`, `reopen_payload_bytes=0`, `reopen_payload_sha_checks=0`, bit-exact replay, `max_live_handles=1` |
| `NB0-G7` Zero-Alloc & Determinism | **PASS** | `4/4` tests passed (`501.1701ms`), `0` leaks, `0` bad frees, `0` warm allocs across `256` calls; `run-01 == run-02` (`f33bab87222131f625bbdffacd35ef405bfe5ef6159c75620ad78daad0b92b13`) |
| `NB0-G8` Closeout & R02 Seal | **PASS** | Manifest generated last (`0` mismatches), Workbench R02 Notebook + Library registered & verified |

## Notable Empirical Discovery During Engineering

- Plastic/sticky handles (room `16`) leave an unrecoverable scar residual on `undo(a)`, causing naive `ab` vs `ba` probing to report a false non-commuting hinge (`7` vs `6`). Gating commutator whiskering on reversible/elastic handles (`digests_eq(undo(a), base)`) cleanly separated plastic irreversibility from hinge non-commutativity (`6/6` exact).
- Separating scar-based elasticity (`digests_eq`) from non-zero `undo_cost` kept rooms with positive `undo_cost` (`19, 20..22, 27..28`) accurately classified as elastic with non-zero radius cost.

## Limits

- Synthetic deterministic 32-room Dark Cave calibration only (`northstar-n05-audit` metadata used strictly for `15.5%` cliff and `14.4%` continuation-split calibration).
- Odin test executable is auto-removed by `odin test` after execution (`test_binary_retained: false`).
- Scientific qualification remains **`HOLD`**; no external model/network/GPU contact.

