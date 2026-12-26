# DONOR AND PORT INVENTORY · `ophidian-articulus-v-a002`

All 59 donor files across 9 roots remain **100% unmodified** (verified pre- and post-run by `oracles/verify_ophidian_a002.py`).

| Root | Role in A002 | Live Invocation Status |
| --- | --- | --- |
| `tilewires/src/` | `TileChip`, `Axon_Packet_64`, `tw_packet_seal`, `tw_packet_verify`, `chip.pipes` delay ring | **LIVE** on every `N1` tick |
| `tilewires-a002/src/` | `Tw2_Walsh_Ep`, `Tw2_Cap_Ep`, `tw2_compile` (port/boundary DRC), `tw2_sever`, `tw2_ablate_organ`, `tw2_freeze_plasticity`, `tw2_set_delay` | **LIVE** on every `N1` tick & preflight |
| `walshveil/src/` | `wv.fwht_column` (16-pt exact integer FWHT inside `Tw2_Walsh_Ep`) | **LIVE** on every `REL_A`/`REL_COOP` tick |
| `cap-frozen/src/` | `cap.cap_pred`, `cap.cap_observe_online` (inside `Tw2_Cap_Ep`, sparse residual `E` + factors `F`) | **LIVE** on every `REL_B`/`REL_COOP` tick |
| `credit/src/` | `crd.crd_clamp` | **LIVE** inside `op2_types.odin` |
| `cbwa-v2/src/` | `seal_generation_envelope`, `verify_gen_chain_handoff`, `reconstitute_from_sealed_generation` | **LIVE** post-run crystal seal (`196 B`) |
| `liquid_transducer-a003/src/` | Conceptual origin of `V_LST_MU` viscosity law only | **NOT invoked in hot loop** (honest label per §5.2) |
| `janus/src/`, `kitsune-fst/src/` | Custody-pinned inherited collection / reference | Read-only custody verified |
| `hephaestus/src/` | Audited for `G0` GPU backend compatibility (`REC-13`) | Not invoked (see `EXECUTION-PATH-MATRIX.md`) |

## Bounded Experimental Adapters (§5.3)

1. **`tw2_ep_walsh` 1-bin emission limitation:** `Tw2_Walsh_Ep.on_tick` emits 1 of 16 FWHT spectrum bins per tick (`bin = tick & 15`), so a receiver cannot invert a single tick's packet to recover the latest sample `x_t`.
   - **Minimal adapter (`op2_live_anatomy.odin`):** After calling `tw2_ep_walsh.on_recv` (which executes real `wv.fwht_column`) and CRC-verifying `tw2_ep_walsh.on_tick`'s emitted packet, sender node 0 reads **its own** stored `walsh_ep.samples[(write_idx - 1) & 15]` (never evaluator `ev.x_bit`) and packs `{sender_feat, out_b[0].payload[0]}` into a CRC-sealed `Axon_Packet_64` pushed onto `chip.pipes[0]`.
2. **`REL_A` binary prediction:** `Tw2_Walsh_Ep` computes a spectrum rather than a binary target prediction; `Live_Body.w_bin_acc[16]i16` provides the minimal `x_idx -> sign` adapter updated strictly on `REL_A` feedback.
3. **`Tw2_Cap_Ep` column subspace isolation:** `REL_B` uses `col = 0`; `REL_COOP` uses `col = 1 + got_x` (verified wire packet) or `col = 3` (severed/delayed/CRC-failed wire). Zero cross-relationship contamination (`PF-09` verified).
