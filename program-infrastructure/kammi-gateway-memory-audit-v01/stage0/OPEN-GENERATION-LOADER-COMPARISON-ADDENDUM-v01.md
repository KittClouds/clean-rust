# Stage 0 · Loader overlap and phase attribution

**Disposition:** `STAGE0_LOADER_OVERLAP_MEASURED__WILD02_AND_QPS_PRESSURE_LOCALIZED__NO_SERVING_CHANGE`

This follow-up used one unchanged scratch generation to compare the existing concurrent loader path with a temporary sequential diagnostic path. A second pass added observable phase boundaries around QPS and WILD-02. The source was restored byte-for-byte after measurement.

## Scope

- Generation: `live-20261202T085007880Z`, 10,002 spans.
- Manifest SHA-256: `d82137e36d49a4f66659dd8c7125ec4978a366db7ee37cf0049b8342d86aa1d1`.
- Ten registered data files were checked against their manifest SHA-256 and BLAKE3 values on every open.
- Three independent process runs per mode: concurrent and sequential. One additional concurrent/sequential pair used 150 ms phase checkpoints.
- Dev-profile diagnostic only; no ONNX embedder, retrieval query, or production gateway was involved.
- Allocator figures count requested Rust global-allocator bytes. External Private Bytes and Working Set were sampled every 25 ms. Brief spikes below the sampling interval may be missed.

## Repeated mode comparison

| Metric, median of 3 | Concurrent | Sequential diagnostic | Difference |
|---|---:|---:|---:|
| Peak requested Rust heap | 259,681,020 B (247.65 MiB) | 183,774,978 B (175.26 MiB) | −75,906,042 B (−72.39 MiB) |
| Peak process Private Bytes | 293,801,984 B (280.19 MiB) | 216,522,752 B (206.49 MiB) | −77,279,232 B (−73.70 MiB) |
| Peak Working Set | 290,177,024 B (276.73 MiB) | 291,438,592 B (277.94 MiB) | +1,261,568 B (+1.20 MiB) |
| Open duration | 10.89 s | 12.81 s | +1.92 s sequential |

Both paths ended at the same **174,772,682 B (166.68 MiB)** of live requested Rust allocations. Cumulative allocation was also effectively equal: 486,409,910 B concurrent versus 486,407,917 B sequential. The difference is therefore a lower peak from avoiding overlapping loader work, not less total allocation or a smaller loaded generation.

The sequential path reduced Private Bytes peak by about 26%, but did not reduce peak Working Set. It should not be adopted by itself as a physical-memory fix. The timings are descriptive dev-build measurements, not an accepted performance benchmark; file-cache and machine load varied.

## Bracketed sequential pass

The extra pass paused briefly at each boundary so the 25 ms sampler could capture checkpoints. Private Bytes were:

| Boundary / interval | Peak Private Bytes | Reading |
|---|---:|---|
| After snapshot | 29,220,864 B (27.87 MiB) | Base before derived indexes |
| QPS loader interval | 144,748,544 B (138.04 MiB) | High-water while QPS feed/index work ran |
| After QPS, before WILD-02 | 71,094,272 B (67.78 MiB) | QPS temporary peak had mostly fallen away |
| WILD-02 loader interval | 216,543,232 B (206.51 MiB) | Largest sequential loader interval |
| After WILD-02 | 214,441,984 B (204.51 MiB) | Most of that stage's process memory remained while held |

This localizes two different costs: the QPS stage has a sizable temporary high-water mark, while the WILD-02 stage adds the largest retained footprint. The measurement brackets stages; it does not attribute bytes to individual WILD-02 fields or prove which inner allocation owns them.

## Reconciliation with the earlier inventory

The prior field inventory reported 103.64 MiB of owned capacity on a different 9,957-span generation. This run counted 166.68 MiB live requested heap on 10,002 spans, so the earlier structural inventory missed about 63 MiB on this comparison. The difference is not yet explained by field. In the bracketed run, held Private Bytes exceeded the requested Rust heap by about 37.83 MiB; this also remains unattributed. Neither gap proves allocator fragmentation or ONNX arena retention.

Streaming SHA-256/BLAKE3 hashing remains a useful cumulative-allocation reduction from the prior addendum, but it did not lower open-generation peak. Tiny freshness sets, lookup maps, and the 1.94 MiB TQ2 mapping remain low priority.

## Boundary and next measurement

- The sequential path was diagnostic only and has not been shipped or retained in source.
- No retrieval queries were run, so no query-output parity claim is made.
- Live gateway, Library queue, and production binaries were not modified.
- The next Stage 0 probe should count allocations around QPS feed decode/index construction and WILD-02 binary decode/runtime conversion, then break WILD-02 owned capacity down by `graph`, `discourse`, `passages`, `lower_texts`, and `idf`. Preserve the frozen query set for the later candidate gate.
- Keep Private Bytes and Working Set separate in any candidate decision. A change that lowers commit but leaves Working Set unchanged does not meet a physical-RAM floor by itself.

## Reproducibility artifacts

- `profiles/run-01/loader-mode-comparison-v01/comparison.json` and six per-run JSON/CSV pairs.
- `profiles/run-01/loader-mode-bracket-v01/comparison.json` and two per-run JSON/CSV pairs.
- `diagnostics/Run-OpenGenerationModeCompare-v01.ps1`.
- `diagnostics/stage0_open_alloc_sequential_probe.rs`.
- `diagnostics/generation-loader-bracket-probe.patch` (temporary diagnostic source delta).

All listed outputs contain allocator/process measurements, timings, manifest identity, and paths only. No corpus text, parsed documents, mention payloads, or model outputs were retained.
