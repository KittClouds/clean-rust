# `lst-qst-vk` — Bit-Exact Vulkan 1.3 Acceleration Tile for `LST-a003` & `QST-A001`

Standalone Odin tile + Vulkan 1.3 GLSL 4.60 compute shaders providing **byte-for-byte exact** GPU acceleration for both:
- **`liquid_transducer-a003` (`LST-a003`, `Lst_Cell_640`, `640 B`)** — full selective plasticity, residual-carrying damped complex envelope, fast/slow CUSUM, shelter probe/wake, OOD hold, `Lst_Receipt_64` journaling (`shaders/lst_a003_batch.comp`).
- **`qst` (`QST-A001`, `Qst_Vk_Slot_320`, `320 B`)** — `GROVER_CRYO` (`WHT-16` & `mean_diffusion`), `PARITY_CRYO`, `FEISTEL_MIX` (fwd/inv + `SAFE_AMP_CEIL` refusal), and exact `Qst_Receipt_64` hash-chain sealing (`shaders/qst_batch.comp`).

Reuses frozen `hephaestus/src`, `liquid_transducer-a003/src`, and `qst/src` strictly read-only. Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`. Status: `proposed` / `HOLD` / `ai_only_self_audit`.

## Build & Verify

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1
```

Outputs live under `C:\orraea-odin-target\lst-qst-vk\`.

## Verified Results (NVIDIA GeForce RTX 3080, `VK_LAYER_KHRONOS_validation`)

- Static hygiene (`src/*.odin`): `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`.
- SPIR-V validation (`glslc --target-env=vulkan1.3 -O` + `spirv-val --target-env vulkan1.3`): both shaders valid.
- `PARITY_LST`: **`0` mismatches** (`1,024 × 160` multi-tick + `1,024 × 1` OOD/`label=NONE` edge-case ticks; all `640 B` cells and `64 B` receipts byte-identical).
- `PARITY_QST`: **`0` mismatches** (`1,024 × 24` Grover/Parity + `1,024 × 1` Feistel fwd/inv/overflow ticks; all `320 B` slots and `64 B` receipts byte-identical).
- Validation layer: `val_errors=0`, `val_warnings=0`.
- Steady-state device-local GPU vs 1T Odin CPU (`32` ticks/cell):
  - `LST-a003`: `23.53×` (`N=4,096`), `25.89×` (`N=16,384`), `41.58×` (`N=65,536`: `207.544 ms → 4.991 ms`)
  - `QST-A001`: `3.86×` (`N=4,096`), `28.00×` (`N=16,384`: `27.162 ms → 0.970 ms`), `17.73×` (`N=65,536`)
  - *(Single-run desktop GPU timings fluctuate with boost clock/load; parity is exact.)*

## Notable Defects Caught During Build

1. **`QstSlot` `std430` tail padding:** Added `uint64_t pad3;` so `QstSlot` matches Odin's `#align(64)` `320 B` stride byte-for-byte.
2. **`lst_probe` 64-bit shift-in-short-circuit-OR on NVIDIA/SPIR-V:** Replaced `uint((slut >> addr) & 1UL)` / `((slut & bit) != 0UL) != (want != 0u)` with explicit 32-bit word bit extraction, eliminating the `miss=11` vs `24` mismatch.
3. **`tmask` typo in test harness:** Fixed `0x9669_6996_6996_6996` → `0x9669_6996_6996_9669` in `cli/main.odin`.
