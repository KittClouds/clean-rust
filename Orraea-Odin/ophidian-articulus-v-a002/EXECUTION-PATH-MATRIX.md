# EXECUTION PATH MATRIX · `R0 / R1 / N0 / N1 / G0`

| Path | Task Organ `K` | Policy & Scale | Probe Window | Status in A002 |
| --- | --- | --- | --- | --- |
| **`R0`** | `Reduced_Task_K` | Legacy A001 unscaled (`CUM_MEAN` 1×, `EMA` 16×) | Asymmetric (`V3/V4` 1t, `V5..V7` 8t) | **Executed** (correspondence baseline) |
| **`R1`** | `Reduced_Task_K` | Reconciled `Q4` (`S=16`), shared executor, 3-stage discovery | Equalized `L ∈ {1, 8, 32}` | **Executed** (`788,529,152` ticks @ `130.2M ticks/s`) |
| **`N0`** | `Live_Body` | Legacy A001 semantics | Asymmetric | Implemented in `Exec_Path`; not expanded separately (superseded by `R0→R1` + `R1→N1` ladder) |
| **`N1`** | `Live_Body` (`Tw2_Walsh_Ep` + `Tw2_Cap_Ep` + `TileChip`) | Reconciled `Q4` (`S=16`), shared executor, 3-stage discovery | Equalized `L ∈ {1, 8, 32}` | **Executed** (`394,264,576` live ticks @ `5.4M ticks/s`, `8.7M pkts/s`) |
| **`G0`** | Hephaestus GPU shader backend | Would require full GLSL translation of `Tw2_Cap_Ep`, `Tw2_Walsh_Ep`, `Axon_Packet_64` CRC32, sparse residual `E`, and dynamic probe queue | N/A | **`NOT_APPLICABLE_WITH_JUSTIFICATION` / `OPEN`** — inspected `hephaestus/src/` (`h_dispatch.odin`, `h_types.odin`, `h_cpu_ref.odin`): no `TileWires`/`CAP`/`OPHIDIAN` kernel exists; CPU-native `N1` delivered `5.4M live ticks/s` cleanly (`394.3M` ticks in `72.4 s`), making shader translation unnecessary and preserving direct native donor execution rather than a translated facsimile. |
