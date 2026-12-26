# PERFORMANCE REPORT (`REC-13`)

Measured directly from `run1` (8-thread native CPU, Odin `-o:speed -microarch:native`, `Windows` x86-64):

| Metric | `R1` (Reconciled Reduced) | `N1` (Live `TileWires-a002` + `WALSH` + `CAP`) | Ratio |
| --- | ---: | ---: | ---: |
| Cells executed | 752 | 752 | 1.0× |
| Total ticks | 788,529,152 | 394,264,576 | 0.5× |
| Wall-clock time | 6,056 ms | 72,446 ms | 12.0× |
| **Ticks / second** | **130.2M ticks/s** | **5.4M live-ticks/s** | **24.1×** |
| **Real `Axon_Packet_64` / sec** | N/A | **8.7M pkts/s** | — |
| Real `wv.fwht_column` WALSH ops | 0 | **321,915,698** (~4.4M/s) | — |
| Real `Cap_Model` CAP ops | 0 | **383,640,742** (~5.3M/s) | — |
| Total dev-pass wall time | — | `173,605 ms` (`run1`) / `196,482 ms` (`run2`) | — |
| Binary size | — | `551,424` B (`c1749ff8c46017a5...`) | — |
| Retained `cbwa-v2` crystal | — | `196` B (`cbwa_ok = true`) | — |

## Backend Decision (`G0` / Hephaestus)

Hephaestus (`Orraea-Odin/hephaestus/src/`) was inspected directly (`h_dispatch.odin`, `h_types.odin`, `h_cpu_ref.odin`). It exposes no `TileWires`, `CAP`, `WALSH`, or `OPHIDIAN` GPU kernel. Because CPU-native live execution already achieves **`5.4M live-ticks/s` and `8.7M CRC32 packets/s`**, translating `Tw2_Cap_Ep` + `Tw2_Walsh_Ep` + CRC32 + dynamic probe queues into GLSL shaders was **not executed** (preserving direct native donor invocation instead of a shader facsimile). `G0` is explicitly marked `NOT_APPLICABLE_WITH_JUSTIFICATION`.
