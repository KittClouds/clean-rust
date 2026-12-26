# `ophidian-articulus-v-a001` — Inspection & Cleanup Receipt

Mandatory receipt per `AGENTS.md` (*Mandatory · Inspect & Clean Up*).

## A. Preflight Source Inspection

Read actual donor implementations prior to writing code:
- `tilewires/src/tw_axon.odin`, `tw_chip.odin`
- `tilewires-a002/src/tw2_ablations.odin`, `tw2_endpoints.odin`, `tw2_phase_drc.odin`
- `liquid_transducer-a003/src/lst_viscosity.odin` (confirmed `mu_q16` tracks active crystal error rate, not unexecuted alternatives)
- `cap-frozen/src/cap_types.odin`, `cap_kernels.odin`
- `walshveil/src/wv_fwht.odin`, `credit/src/crd_kernels.odin`, `janus/src/janus_types.odin`, `hephaestus/src/h_types.odin`
- Hash-pinned **59 frozen `.odin` files across 9 roots** (`CUSTODY-BASELINE.json`).

## B. Defects Discovered & Repaired

1. **`TileChip` stack overflow (`src/op_anatomy.odin`):** Heap-allocated `TileChip`, `Tw2_Walsh_Ep`, and `Tw2_Cap_Ep` with `defer free(...)`.
2. **Stage A `packets_sealed` undercount (`src/op_anatomy.odin`):** Internal `tw2_emit_pkt` seals in `COOP` mode weren't counted (`verified=4,160` vs `sealed=3,840`). Added counter + oracle assertion `pkts_verified == pkts_sealed` (`4,160 == 4,160`).
3. **Midpoint ablation `t` reset bug (`src/op_organism.odin`, `src/op_tournament.odin`):** Added `t_offset: u32 = 0` to `step_organism_lifetime` so post-intervention halves continue at `t = n_ticks/2 .. n_ticks - 1`.
4. **Unthrottled reactive bypass on `H2_VOID` (`src/op_organism.odin`):** Initial `V6` run bypassed `tau` whenever `err_ema_q8 >= 90`, causing `1,824` wasted `VOID` probe ticks. Gated stressed reconsideration through `due >> 1` (cutting `H2_VOID` waste `1,824 → 791`, **`-56.6%`!**) and raised `V2_COMPETENCE` threshold from `76` (`30%`) to `97` (`38%`) so `V2` genuinely tests reactive failure-only probing on `H5` (`28–30%` discovery vs `V6` `100%`).

## C. Verification Executed

- Hygiene (`verify_ophidian.py`): `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`.
- Build: `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors` (`484,352` B, SHA-256 `ae10ebd507f4f427bcde65fff04217d23ed5fa996dcdfea398bebd9bb776f1fb`).
- Unit tests: `4/4` PASS (`7.4 ms`, `0` leaks).
- Full scale dual-run: **`4,294,967,296` ticks** (`1,048,576` lifetimes × `256` cells) × 2 runs → `determinism_exact = true` (`final_chain_root = dac2ed80aae40440`), `cbwa_ok = true` (`688` B).
- Custody: **`59/59` frozen donor files unchanged** (`0` modified, `0` missing).

## D. Remaining Unresolved Items

Documented transparently in `NEGATIVE-RESULTS.md` NR-1..NR-4 (probe-window equalization for `V3/V4`, matched-schedule replay ablation, static `V5` outperforming `V6` on `H7/H5/H2`, `V3` beating `V6` on sealed `H8`, CPU-only execution, `ai_only_self_audit`). Disposition: **`PARTIAL__SCIENTIFIC_OBLIGATIONS_OPEN`**, qualification **`HOLD`**.
