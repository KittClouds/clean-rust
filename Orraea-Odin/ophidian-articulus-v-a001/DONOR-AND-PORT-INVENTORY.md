# Donor & Port Inventory (`ophidian-articulus-v-a001`)

Inspected directly from source prior to implementation. All **9 donor roots** are hash-pinned read-only in `CUSTODY-BASELINE.json` (zero mutations permitted).

| Donor | Actual Inspected Files | Admitted Role / Key Symbols | Assessment & Limitations |
| --- | --- | --- | --- |
| **`tilewires`** | `tw_axon.odin`, `tw_chip.odin` | Transport & packet fabric: `TileChip`, `Axon_Endpoint`, `Axon_Packet_64` (`64 B`, `#align(64)`), `tw_crc32`, `tw_packet_seal`, `tw_packet_verify`, `tw_wire`, `tw_init`, `tw_add_tile` | Directly reused in Stage A & Stage B for real CRC32-sealed inter-organ communication. |
| **`tilewires-a002`** | `tw2_endpoints.odin`, `tw2_ablations.odin`, `tw2_phase_drc.odin` | Typed organ adapters + native ablations: `tw2_ep_walsh`, `tw2_ep_cap`, `tw2_compile`, `tw2_ablate_organ`, `tw2_sever`, `tw2_freeze_plasticity` | Directly reused. Note: `tw2_ep_walsh` uses `.SPECTRUM_COEFF` and `tw2_ep_cap` accepts `TW2_PORTS_CLASSICAL` (includes `.SPECTRUM_COEFF`), so wire `(WALSH -> CAP)` passes `tw2_compile` DRC cleanly! |
| **`walshveil`** | `wv_fwht.odin` | Organ A math: live `fwht_column` invoked inside `tw2_ep_walsh` | Exact zero-float integer FWHT. Sees **only `X`** feature channel. |
| **`cap-frozen`** | `cap_types.odin`, `cap_kernels.odin` | Organ B math: live `cap_observe_online` & `cap_pred` invoked inside `tw2_ep_cap` | Exact `C = F + E` conservation. Sees **only `Y`** feature channel in `REL_B`. |
| **`liquid_transducer-a003`** | `lst_viscosity.odin` | Audited & invoked in Stage A (`lst_cell_init`, `lst_tick`, `mu_q16`) + inspires `V6_LST` | **Key source finding:** Liquitsugi's `mu_q16` tracks the *normal error rate of an active crystal* (`LST_FAST_ALARM=14`, `LST_SLOW_ALARM=1600`, `LST_REARM_TICKS=64`), NOT epistemic viscosity over *unexecuted alternatives*. `mu_q16` cannot solve `H5 · SILENT BLOOM` directly without an external reopening schedule. |
| **`credit`** | `crd_kernels.odin` | Used by `cap-frozen` (`crd_clamp`) and inspires `V7` signed relational credit attribution (`crd_clamp` imported directly in `src/`) | Zero-float, zero-div. |
| **`janus`** | `janus_types.odin` | Inspected; temporal bidirectional shadow organ (`j_fwd`/`j_rev`) not needed in minimal 2-organ `SOMA PRIMA` anatomy | Kept read-only & pinned; documented as optional future organ. |
| **`cbwa-v2`** | `continuation_envelope.odin` | Live crystal seal & byte-exact reconstitution of `CANDIDATE-FREEZE` state | Requires `-collection:kitsune`. |
| **`hephaestus`** | `h_types.odin` | Inspected std430 ABI contracts (`Legion_Inst_32`, `Dispatch_Request`) | This run executes **native CPU-reference Odin** (parallelized across host threads) to guarantee 100% direct donor equivalence with zero shader-translation approximations. GPU execution is recorded as `NOT_USED_CPU_NATIVE_REF`. |
