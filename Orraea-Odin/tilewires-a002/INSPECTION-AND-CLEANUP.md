# `tilewires-a002` — Inspection and Cleanup Receipt

- **Date:** 2026-12-25
- **Scope:** `C:\code land\clean-rust\Orraea-Odin\tilewires-a002\`, `C:\code land\clean-rust\Orraea-Odin\Tile-Tech\` (`tiles.json`, `INDEX.md`, `095-tilewires-a002` junction)
- **Frozen predecessor & donor audit:** Zero edits to `tilewires/` (`a001`), `cap-frozen/`, `walshveil/`, `holo/`, `qst-v3/`, `holotsugi/`, `palindromia/`, `tubulina/`, `tubulina-v2/`, `physis/`, or any other frozen tree.

## 1. What was inspected

- `tilewires/src/tw_endpoint.odin`, `tw_chip.odin`, `tw_axon.odin`, `tw_tubulina.odin` (preflight audit of all 6 reference-adapter defects).
- Native donor APIs in `cap-frozen`, `walshveil`, `holo`, `qst-v3`, `holotsugi`, `palindromia`, `tubulina`, `tubulina-v2`, `physis`.
- All `tilewires-a002/src/*.odin` files (static hygiene scan, memory tracking, causal sensitivity, standalone parity, control honesty, ablations, DRC boundaries).

## 2. Defects discovered

1. **Inherited `a001` reference-adapter defects (all resolved in `a002`):**
   - `QST` discarded `q3.step` return value and emitted `last_val`.
   - `CAP`, `HOLO`, `QST` emitted pass-through `last_val`; `HOLO` never bound incoming data into `holo_acc`.
   - `TUBULINA-V2` ignored received packets; `PHYSIS` ignored `phy_octant` and emitted collapsed classical `p0_u` instead of phase-bearing cyclotomic amplitudes.
   - `HOLOTSUGI` emitted `0` with `TW_BELNAP_TRUE` on read failure and erroneously carried `.QUANT_BRIDGE`.
   - `tw_adp_ctl` returned `true` for unsupported control ops.
   - Monolithic `Tw_Adapter_State` (`7,744 B`) wasted memory on every endpoint.
2. **`a002` build/test defects caught and repaired before sealing:**
   - Non-addressable slice `v[:]` in `tw2_phase_drc.odin` → copied to addressable `v_loc := v`.
   - Wrong CAP constant/field name (`CAP_MAX_FACTORS`/`.active` → `CAP_MAX_F`/`state == u8(cap.Cap_Factor_State.ACTIVE)`).
   - Stack-escape warning in `tw2_test.odin` helper `run_pipe` → passed caller-owned pointers.
   - `fmt.sbprintf` unescaped `{` in `cli/main.odin` `causal_probe` → split with `fmt.sbprint`.
   - `tw2_tub_tick` did not sync `s.core.epoch -> s.head.epoch` after catastrophe, causing `11` spurious stale-epoch fences in `QUANT_MEASURE_R4` → synced `s.head.epoch = max(s.head.epoch, s.core.epoch)` (`refused_fence: 11 -> 0`).
   - Ablation tests initially reused unreset endpoint structs across `tw2_instantiate` trials → re-initialized fresh endpoint structs per trial.

## 3. What was repaired, removed, or consolidated

- Replaced monolithic `Tw_Adapter_State` with 8 lean typed endpoint structs (`80 B..4,272 B`) sharing a `32 B` `Tw2_Ep_Head` header.
- Added exact $\mathbb{Z}[\zeta_8, 1/\sqrt{2}]$ cyclotomic packing/validation (`tw2_pack_phase`/`tw2_unpack_phase`), explicit `TW2_PF_QUANT_PHASE` / `TW2_PF_MEASURED` boundary flags, functional ports (`Port_Kind`/`Port_Set`, incl. CAP `SCALAR_PRED`/`FACTOR_LAW`/`RESIDUAL_ERR`), `tw2_compile` DRC extension, 6 native ablation primitives (`tw2_ablations.odin`), and `1,048 B` immutable `Tw2_Anatomy`.

## 4. What mathematics or interfaces changed

- Compatible extension only: frozen `Axon_Packet_64` (`64 B`), `Axon_Endpoint`, `TileChip`, `tw_compile`, and `tw_run` are **unchanged and inherited directly**.
- `HOLOTSUGI` flags tightened from `{.SELF_MENDING, .QUANT_BRIDGE}` to `{.SELF_MENDING}`.

## 5. Experiments / checks rerun

- Full `tilewires-a002/build.ps1` rerun after all repairs:
  - `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
  - Inherited `tilewires/src` (`a001`) regression: `3/3` passed (`481.1µs`)
  - `tilewires-a002/src` unit tests: `5/5` passed (`661.4µs`, `0` leaks, `0` bad frees, `0` warm allocs)
  - Dual-pass determinism: `run1 == run2` SHA-256 `463fde8bae33f0842fb13e8ce147c6ba4a41836f4b22b8fc3c8100a78dd3ca20`
  - Python 3 stdlib oracle: `TW2_ORACLE_OK=True`, `failed=[]` (`8/8`)

## 6. What remains unresolved

- `tw.tw_run` hashes `(tick, delivered, drc.digest)` rather than payload contents; payload-level causality is checked directly on endpoint state.
- Multi-packet per-tick lane dispatch (`emit_buf[ln]`) is not yet in frozen `tw.tw_run`.
- Only 8 tiles currently ship `tw2_ep_*` functional adapters; qualification remains `HOLD` (`ai_only_self_audit`).
