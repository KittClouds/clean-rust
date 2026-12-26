# `tilewires-a001` — Negative Results, Refusals & Boundaries

1. **Frozen donor trees remain unmodified.** The underlying incompatibilities (`dendrite_axon.Axon_Event_64` vs `axon_tile.Axon_Event_64`, `da_bus_send` `u8` payload/no CRC/8-node cap, `axt_xbar_push` silent dormant drop, `tubulina` ignoring `Command.deploy_tau_quiesce`, and unbridged `Tip` shrinkage) still exist inside the frozen donor directories. `tilewires` fixes them cleanly at the adapter/fabric layer (`tw_axon.odin`, `tw_tubulina.odin`) without altering historical experiments.
2. **Intentional DRC refusals (negative tests verified):**
   - `DRC_ZERO_LOOP`: `WALSH -> CAP -> WALSH` with `delay=0` is refused with `ERR_ZERO_DELAY_LOOP`.
   - `DRC_QUANT_DOMAIN`: `PHYSIS [.QUANT] --QUANT_PHASE--> QST [quant-inspired]` is refused with `ERR_QUANT_DOMAIN`.
3. **Intentional Tubulina refusal (verified):**
   - Two bit-flips injected on the same tick exceed `tb2.log_repair`'s `2 B/tick` single-flip rewind capacity and are refused with `Axon_Op.FENCE` + `TW_BELNAP_CONTESTED`.
4. **Initial build/test defects caught and repaired during `a001` (not hidden):**
   - Name collision between `tw_chain` in `tw_axon.odin` (hash chain) and `tw_chip.odin` (DSL wire chain) → renamed hash helper to `tw_hash_chain`.
   - `TileChip` (`290,176 B`) stack declarations in tests and CLI → moved to reusable heap allocation (`new(TileChip)` / `defer free`).
   - Test placement bug: placing a `KINESIN` motor at `z = tip_len - 1` caused `motor_step_steric_tasep` to legitimately *deliver* the cargo off the tip on the catastrophe tick before the tip shrunk. Fixed by placing the motor at `tip_len - 3` and tracking `track_tally.detached` delta directly rather than `active` delta.
   - `fmt.sbprintf` unescaped `{` in `cli/main.odin` produced `%!(MISSING CLOSE BRACE)` in `tw_raw.json` → emitted `{` and `}` via `fmt.sbprint`.
5. **Scope limits / unresolved:**
   - `TileChip` caps at `TW_MAX_NODES = 16` nodes per chip.
   - Only `8` tiles have shipped `Axon_Endpoint` adapters in `tw_endpoint.odin` (`CAP`, `WALSH`, `HOLO`, `QST`, `HOLOTSUGI`, `PALINDROMIA`, `TUBULINA-V2`, `PHYSIS`); the remaining tiles remain unadapted.
   - `holotsugi` and `qst-v3` are referenced as donors without adding new `Tile-Tech/01-tiles/` junctions in this pass.
   - No real quantum hardware, GPU acceleration, or human adjudication (`review_kind: ai_only_self_audit`, `scientific_qualification: HOLD`).
