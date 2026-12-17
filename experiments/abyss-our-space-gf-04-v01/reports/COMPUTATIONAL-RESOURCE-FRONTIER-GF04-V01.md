# GF-04 Computational Resource Frontier v01

## Admission ceilings

| Guard | Admitted value | Enforcement |
|---|---:|---|
| One mapped fixture | 32 MiB | File length checked before mapping |
| Frozen fixture aggregate | 64 MiB | Aggregate checked before population mapping |
| Objects per fixture | 16,384 | Header validated before payload allocation |
| Dimensions | 128 | Header validated before indexing |
| Queries per fixture | 8 | Header validated before use |
| Process working set | 256 MiB | Guarded launcher samples `PeakWorkingSet64`, kills and records refusal if exceeded |
| Cargo build jobs | 1 | Serialized workspace test and release build |
| Cargo target | `D:\abyss-gf04-target-20261212` | Build/test output kept off `G:` |

The population reader also checks exact file layout, payload alignment, integer coordinate range, and overflow-safe dimension arithmetic before using `memmap2` and zero-copy `bytemuck` views. Small bounded vectors are allocated only after header gates. The process sampler did not install a Windows Job Object hard commit/virtual-memory cap; the 256 MiB gate is specifically a working-set guard.

## Observed run

| Measure | Result |
|---|---:|
| Frozen population bytes | 38,694,656 |
| Candidate coordinate values | 9,662,464 |
| Candidate source bytes scanned once for norm-index construction | 38,649,856 |
| Shared block norm-index storage | 9,662,464 |
| Packed bitplane artifacts | 15,701,504 |
| Candidate source retained alongside bitplanes | 38,649,856 |
| Rust run evidence output | 15,873,820 |
| Process wall time | 5,184 ms |
| Process CPU time | 4,906 ms |
| Peak working set | 54,759,424 bytes (52.2 MiB) |
| Working-set guard | 268,435,456 bytes (256 MiB) |
| Peak paged memory | 12,013,568 bytes |
| Peak virtual memory | 4,403,834,880 bytes |

The run completed with exit code 0 and did not exceed the working-set guard. V03 independently verified 151,424 live compatible-bound intersections. `G:` had 245,760 bytes free and belongs to another campaign; it was not touched. `D:` held Cargo targets. Source and result artifacts stayed in the campaign workspace on `C:`.

## Complete work and amortization

The 168 coordinate-block policy runs saved 5,521,408 logical coordinate reads (9.52%) relative to 57,974,784 per-query full-scan opportunities. Constructing the reusable candidate-norm index scanned all 9,662,464 candidate coordinates and wrote 9,662,464 bytes of norm metadata. For the two query IDs per population, the required index work erased the logical scan reduction. Median certificate-loop times were 1.832 ms fixed, 1.768 ms query-energy, and 2.937 ms decision-conditioned; exact scan median was 0.337 ms. Query-energy selected different blocks only on shifted-energy fixtures.

Bitplane storage was built from authoritative source after the source map and SHA validation; all 28 compressed payloads remain next to the original vectors. That overlap is counted. Decoder/query preparation, interval checks, direct full decode and exact scan are separately timed in the raw log. The packed representation stores 13 bits per coordinate but still used 13 planes for all nonzero ranking cases. Median progressive certification was 10.231 ms; direct compressed evaluation was 4.070 ms (14.07x exact scan median of 0.182 ms).

Differential group changes hold a previous representation while constructing its replacement in order to record overlapping-generation peak bytes. The source remains live during both. The estimated pairwise table is reported only as a comparator; it was never allocated.

Population boxes are built from all source candidate coordinates before query refinement. The exact box count pruned is reported separately from construction and exact refinement. The output/evidence directory size is included; Library registration time is not treated as algorithm runtime.

## Limits of resource evidence

All measured queries ran after all fixtures had been mapped and hashed, so the measurements are warm-process observations. The sampler did not expose physical bytes read or page faults. Mapped-page coverage and logical bytes are reported separately and must not be read as disk-I/O savings. No cold-cache timing, external query, larger-than-16,384 scale, or production device result is claimed. The benchmark is a small deterministic synthetic frontier; it is not a statistically powered service-level benchmark.
