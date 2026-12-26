# `tilewires-a002` — Negative Results, Refusals & Boundaries

1. **Intentional DRC refusals (all verified):**
   - `PHYSIS [.QUANT] --AXON_CRC--> CAP`: rejected (`ERR_QUANT_DOMAIN`, unmeasured quantum leak without `.QUANT_BRIDGE`).
   - `PHYSIS [.QUANT] --QUANT_PHASE--> QST [quant-inspired]`: rejected (`ERR_QUANT_DOMAIN`).
   - `PHYSIS [.QUANT] --QUANT_PHASE--> HOLOTSUGI [.SELF_MENDING]`: rejected (`ERR_QUANT_DOMAIN`; spurious `.QUANT_BRIDGE` removed from `HOLOTSUGI`).
   - `CAP(.FACTOR_LAW) --AXON_CRC--> WALSH`: rejected (`ERR_QUANT_DOMAIN`, incompatible functional port contract).
   - `WALSH <-> CAP` (`delay=0`): rejected (`ERR_ZERO_DELAY_LOOP`).
   - Replacing `TUBULINA-V2` with `QST` via `tw2_replace_organ` on `QUANT_MEASURE_PIPE`: rejected by DRC.
2. **Intentional runtime refusals (all verified):**
   - Non-unitary `.QUANT_PHASE` packet sent to `TUBULINA-V2` → `.REFUSED_QUANT_DOMAIN`.
   - Out-of-range symbol (`99`) sent to strict-range `QST` → `.REFUSED_CONTAM_LINEAGE` + emits `TW_BELNAP_CONTESTED`.
   - Severe unhealable corruption in `HOLOTSUGI` (or 1-bit flip with `tw2_disable_repair`) → emits `TW_BELNAP_CONTESTED` (never disguised as `0` with `TW_BELNAP_TRUE`).
   - Unsupported control operations (`.CREDIT`, `.GRAFT`, etc.) → `on_ctl` returns `false` on all 8 endpoints.
3. **Observed cyclic fence behavior in `FANO_NEURO_7` (`refused_fence = 18`):**
   - When `TUBULINA-V2` undergoes catastrophe inside the cyclic Fano tissue, its `.FENCE` packet bumps its Fano neighbors' `node_gen` from `1` to `2`. Other nodes still at `epoch = 1` sending packets to those bumped neighbors are legitimately refused by `Axon_Fabric` (`18` stale-epoch refusals) until their epochs advance.
4. **Defects discovered and repaired during `a002`:**
   - `tw2_tub_tick` initially emitted post-catastrophe packets using `s.head.epoch` (`1`) while `tw_tub_step` had bumped `s.core.epoch` (`2`), causing `11` spurious self-fences on `QUANT_MEASURE_R4` (`11 -> 0` after syncing `s.head.epoch = s.core.epoch`).
   - Frozen `tw.tw_run` hashes only `(tick, delivered, drc.digest)` into `c.root`, NOT payload contents; `QUANT_MEASURE_R0` and `QUANT_MEASURE_R4` therefore share the same transport `origin_root` when both deliver `46` packets cleanly — causality is verified directly on endpoint mathematical state (`tip_len 30 vs 2`, `HOLOTSUGI` sheet, `CAP pred 80 vs 66`).
5. **Boundaries / unresolved:**
   - Frozen `tilewires/src` (`a001`) still contains its historical `Tw_Adapter_State` reference adapters (preserved untouched for sealed `a001` parity).
   - Frozen `tw.tw_run` still routes `emit_buf[0]` across lanes (`ln = 0..width-1`); multi-packet emission per tick on wide wires remains an optional future `tw_run` extension if needed.
   - `TileChip` remains `290,176 B` (`TW_MAX_NODES = 16`); `Tw2_Anatomy` (`1,048 B`) allows thousands of creatures to share immutable topology and reuse a scratch `TileChip`.
   - Qualification remains `HOLD` (`ai_only_self_audit`).
