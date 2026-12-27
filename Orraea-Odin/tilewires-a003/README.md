# TILEWIRES-A003 (TileWires V3) — Drop-In V2 + Chiralia + Holonomia + GOOnomics Fabric

**Campaign:** `tilewires-v3-v01` · **Attempt:** `tilewires-a003`  
**Status:** `proposed` · `HOLD` · `ai_only_self_audit` (exploratory research, not promoted or independently reviewed)

## Overview

`tilewires-a003` (**TileWires V3**) strictly inherits frozen **TileWires V1** (`tilewires/src`) and **TileWires V2** (`tilewires-a002/src`) without modifying a single byte of any prior lab, while integrating **`CHIRALIA-A001`**, **`HOLONOMIA-A001`**, and **GOOnomics** (`GMN-A001` + `MYCELIUM-SIGNAL-A001` + `STEM-CELL-A003`) as first-class physical wire media and typed endpoints under one drop-in schematic API.

- **Exact V2 Parity (`5/5` cellular chips bit-identical):** `Tw3_Chip` embeds `tw.TileChip` directly at offset 0. Any V2 netlist compiled and run through `tw3_compile` / `tw3_run` produces bit-for-bit identical DRC digests, deliveries, refusals, and `origin_root` as V2, and inherits all 6 V2 ablations.
- **Zero Clobbering:** All 5 imported frozen donor trees (`tilewires`, `tilewires-a002`, `chiralia-a001`, `holonomia-a001`, `gmn-a001`) are verified `0` modified files; inherited V1 (`3/3`) and V2 (`5/5`) regression tests pass inside `build-tilewires-a003.ps1`.
- **Ultra-Strict Static Hygiene (`src/*.odin`):** `5` files, `0` floats, `0` `do`, `0` `/` division, `0` `%` modulo, `0` heap allocations (`-vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`).

## Source Modules (`src/`)

| File | Role | Key Feature |
| --- | --- | --- |
| [tw3_types_drc.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/src/tw3_types_drc.odin) | `Tw3_Chip` (embeds `tw.TileChip`), V2-compatible DSL + 5 V3 physical wire builders, V3 Topological + GOOnomics Static DRC | Rejects `7/7` illegal schematics at compile time (V2 quant leak, Chiral parity, unsafe stealth, GMN hybrid-stealth trap, `w>1` cladding dilution, `r>=8` relay cliff, un-pored membrane) |
| [tw3_chiral_bus.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/src/tw3_chiral_bus.odin) | Live `CHIRALIA-A001` `32×32` crater-proof Floquet chiral wire substrate | Automatic crater detour up to `d=15/16` (1-cell bridge), receiver-side crater-depth sensor (`+d` latency), clean `d=16` guillotine U-turn detection |
| [tw3_holonomia_bus.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/src/tw3_holonomia_bus.odin) | Live `HOLONOMIA-A001` `32×32` zero-key camouflaged `Z_256` + `Q_8` gauge bus | `99.6%` (`2,039/2,048 B`) RAM mutation/hop, instant `2×2` curvature single-edge forgery healing, Discrete Stokes dead-crater perimeter verification |
| [tw3_goo_bus.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/src/tw3_goo_bus.odin) | Live `GMN-A001` + `MYCELIUM-SIGNAL-A001` + `STEM-CELL-A003` GOOnomics bus | Exact `gmn_lerr == 0` conservation across `w=1` `K=2` Dirichlet-252 stealth lanes (`0` scars), voltage-gated selective pores (`K=2 → 64`), and 31-hop `cold(r=6) → warm(r=3)` adaptive trunks |
| [tw3_endpoints_ablations.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/src/tw3_endpoints_ablations.odin) | Unified `tw3_run`, `Tw3_Holonomia_Ep` (`Tw2_Ep_Head` drop-in organ), V2 ablations + 4 V3 spatial/fault ablations | `tw3_ablate_crater`, `tw3_ablate_gauge_forge`, `tw3_ablate_gauge_crater`, `tw3_ablate_goo_relay` |

## Verification Harness & Reproduction

- Unit tests (`8/8` V3 + `3/3` V1 + `5/5` V2 regression): [tests/tw3_test.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/tests/tw3_test.odin)
- 7-crucible confirmation CLI: [cli/main.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/cli/main.odin)
- Independent Python oracle: [oracles/verify_tw3.py](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/oracles/verify_tw3.py)
- End-to-end build & verification script (outputs exclusively under `C:\orraea-odin-target\tilewires-a003\`): [build-tilewires-a003.ps1](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/build-tilewires-a003.ps1)

```powershell
& "C:\code land\clean-rust\Orraea-Odin\tilewires-a003\build-tilewires-a003.ps1"
```

## Companion Reports

- [RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/RESULTS.md) — exact 7-crucible confirmation scoreboard and dual-run SHA-256
- [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/NEGATIVE-RESULTS.md) — physical-medium overhead, guillotine/snapshot/multi-edge limits, and synchronous per-hop simulation boundary
- [INSPECTION-AND-CLEANUP.md](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/INSPECTION-AND-CLEANUP.md) — preflight audit, post-implementation defects caught & repaired (Dirichlet clamp vs additive drive, `Holonomia_Ep` tick-vs-recv audit), and open boundaries
