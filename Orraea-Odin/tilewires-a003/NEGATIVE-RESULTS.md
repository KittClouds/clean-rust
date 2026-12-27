# TILEWIRES-A003 (TileWires V3) — Negative Results, Limits & Honest Architectural Boundaries

Every known limit, physical ceiling, and engineering tradeoff of **TileWires V3** is documented explicitly here.

## 1. Per-Hop Synchronous Medium Execution vs Multi-Tick Spatial Pipelines

In `tilewires-a003`, each V3 physical wire medium (`CHIRALIA`, `HOLONOMIA`, `GOO_CLAD`, `GOO_PORE`, `GOO_TRUNK`) executes its full physical transit simulation synchronously inside the wire's emission hook (billing the resulting physical latency / crater depth into `pkt.ref_count` and telemetry, while `tw.TileChip`'s delay pipe governs chip-clock scheduling).
- **Consequence:** A wire's physical detour latency (`+d` cycles on `CHIRALIA`, `247 → 39` ticks on `GOO_RELAY_TRUNK`) is measured honestly and attached to packet telemetry, **but does not yet dynamically stall or stretch the outer `tw.TileChip` clock tick schedule** beyond `Wire_Spec.delay`. Coupling true variable-latency physical arrival times into `tw.TileChip`'s clock scheduler is a clean follow-up (`tilewires-a004`).

## 2. Static Slot Bank & Memory Footprint Tradeoff

To stay 100% zero-heap (`alloc_hits = 0`) and keep `Tw3_Chip` deterministic:
- V3 allocates fixed static banks (`TW3_MAX_CHIRAL_BUS = 4`, `TW3_MAX_GAUGE_BUS = 4`, `TW3_MAX_GOO_BUS = 4`). Schematics exceeding 4 buses of one medium are cleanly refused by DRC (`ERR_MEDIUM_CAPACITY`).
- Each `CHIRALIA` bus carries a `32×32` `Domain_Map` (`1 KiB`) + stack `Wire_Grid64` (`8 KiB` during transit), each `HOLONOMIA` bus carries `4 KiB` (`Gauge_Z256` + `Gauge_Q8`), and each `GOO` bus carries a `Gmn_Pool`. Pure `.AXON_V2` wires retain zero V3 overhead.

## 3. Inherited Physical Failure Boundaries (Preserved Explicitly)

Every physical limit proven in the donor tiles remains active inside V3:
1. **`CHIRALIA` Guillotine Wall:** Detours cleanly up to `d = 15/16` (`93.75%` cut, 1-cell bridge), then drops discontinuously to `0` delivery (`2/2` U-turn refusals) at `d = 16/16`.
2. **`HOLONOMIA` Forgery & Snapshot Scope:** Local `2×2` curvature heals single-edge forgeries (`8/8`) cleanly, but multi-edge correlated loops or a `32`-edge logical torus string remain outside single-edge healing; zero-key camouflage protects against partial/spanning-tree/asynchronous reads, not a full simultaneous memory freeze of a closed loop.
3. **`GOO` Hybrid Stealth Self-Refresh Trap:** Enforced directly at compile time (`ERR_GOO_HYBRID_STEALTH_TRAP` when `strict_zero_scar` is combined with `.HYBRID` and `theta_q <= 55`). Strict `0`-scar stealth requires `.PHYSIS` chemistry or `theta_q >= 56`.
4. **`GOO` Selective Pore Threshold Sensitivity:** Voltage-gated pores cleanly separate sub-threshold (`< 80`) from supra-threshold (`>= 80`) signals (`4/4` blocked, `4/4` passed), but signals right at the boundary require clean upstream amplitude discipline.

Qualification remains **`proposed` / `HOLD` / `ai_only_self_audit`**.
