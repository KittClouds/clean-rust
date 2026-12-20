# ABYSS Progressive Atlas · GF-04

**Expedition:** Dive IV · camps IV-00 through IV-05  
**Execution authority:** Owner direct chat GO, 2026-12-12  
**Scientific qualification:** **HOLD**  
**Disposition:** bounded synthetic research complete; no production admission

## Result

The expedition froze 28 immutable populations over four scale points and seven control families. It compared exact integer scoring, arbitrary-decoder intervals, three coordinate-block schedules, signed bitplanes, shared-center residuals, and complete population-block coverage. The independent audit found zero delivered ranking or evidence mismatches.

The exact scan is the economic winner for this scope. Progressive methods produced valid bounded certificates and useful negative findings, but the nonzero-query block and bitplane paths paid more in index construction, interval evaluation, decoding, and verification than they saved. The one clear early-stop case was the zero query, where deterministic ID order settles membership without acquiring candidate coordinates; a direct zero-query shortcut makes even the compressed representations unnecessary.

The frozen source contract is exact integer-grid scoring: stored coordinates and queries are signed integers scaled by `2^-12`, so the exact mathematical dot product is an integer multiplied by `2^-24`. Keys sort by score descending and candidate ID ascending. GF-01's exact dyadic instrument remains the independent floating-point arithmetic control; it is not conflated with its binary64 left-fold reference.

## Six camps

| Camp | Work completed | Bounded result |
|---|---|---|
| IV-00 · The Arithmetic | Pinned the architecture, four foundational passes, GF-02/GF-03 reviews, and Dive IV amendment. Preserved the GF-01 exact-dyadic reference and frozen inputs. | Exact integer score oracle, explicit binary64-vs-dyadic cancellation control, outward decoder intervals, source/generation binding, and resource caps. Original amendment scratch files remain unavailable and are not claimed as replayed. |
| IV-01 · The Residual | Evaluated arbitrary stored `B`, coefficients, explicit residuals, and Cauchy block bounds. | The nonorthogonal decoder identity encloses all three exact dyadic controls. On the Q-grid, block intervals were independently recomputed for 168 policy/query cases. Norm-index construction scans the full source. |
| IV-02 · The Resolution | Implemented a signed 13-bit packed bitplane codec, conservative coordinate cells, interval score bounds, and direct compressed scoring. | The payload is 40.625% of candidate source bytes. Twenty-four of 28 ranking runs needed all 13 planes; the four zero-query runs certified at plane 0. Median direct compressed scoring took 14.07× the exact scan; progressive certification took 10.23 ms median versus 0.182 ms exact scan. |
| IV-03 · The Difference | Built `i32` group centers and `i16` residuals at group sizes 4, 8, and 16; compared shared-center and heterogeneous-residual families. | All 24 arms matched exact top-k. Median absolute residual was 1.40 for shared-center and 5.25 for heterogeneous controls. The representation used 62.5% of raw candidate bytes in both families; no end-to-end compute advantage was established. No quadratic pair table was built. |
| IV-04 · The Decision | Kept membership, ordering, exact score, evidence delivery, and fallback as distinct outcomes. Tested fixed, query-energy, and residual-decision block schedules. | All 168 interval certificates matched independent exact top-k and stopping-stage recomputation. Query-energy saved more logical coordinates than fixed on average, but all schedules were substantially slower than direct exact scan. Zero budget or disabled fallback returned unresolved. |
| IV-05 · The Frontier | Compared complete acquisition, index, memory, codec, differential, population coverage, SIMD comparator, and timing evidence. | 81 of 595 population boxes were eliminated, all in zero-query cases. The other 24 coverage runs refined every box. A bounded wide-SIMD dot kernel was faster than scalar on these integer fixtures, with exact parity. No progressive representation replaces the exact scan for this workload. |

## Frozen populations and parity

The population manifest records 28 files across DEV (`n=128,d=32`), SELECT (`n=1,024,d=64`), SCALE-4096 (`n=4,096,d=64`), and STRESS (`n=16,384,d=64`). Each tier has isotropic, low-rank, shifted-energy, shared-center, duplicate/tie, zero-query, and heterogeneous-residual controls. There are 151,424 objects counting independent role fixtures, 9,662,464 candidate coordinate values, and 38,694,656 frozen input bytes.

The standalone Rust binary opened the fixtures with read-only `memmap2`, validated the fixed header with `memchr`, and viewed the aligned payload through `bytemuck` without materializing a second source matrix. Dense hot state uses contiguous vectors; `hashbrown` checks coverage uniqueness. A `wide` SIMD comparator is included but never substitutes for certified exact scoring. The per-fixture input SHA-256 and generation are carried into certificates.

Independent Python/NumPy verification checked all 56 exact top-10 query sets; recomputed all 168 block intervals, key results, and earliest stopping stages; independently decoded 28 packed bitplane files; checked 135,274,496 coordinate interval containments across all planes; and independently reran all 28 population-box decisions. The decoder's three exact score intervals were checked with rational representations of the binary64 endpoints. The final mismatch count was zero.

The first 21-fixture scout pass is retained separately under `results/gf04-scout-v01/`. The final atlas uses the expanded four-point scale ladder. The scout was not used as an admission basis and does not replace the final receipts.

## Comparative frontier

### Coordinate blocks

Across 168 policy runs, the direct full-scan opportunity was 57,974,784 candidate-coordinate evaluations. The block paths acquired 52,453,376, a 9.52% logical reduction. Fixed order saved 7.14%; query-energy and decision ordering each saved 10.71%. Savings were workload-sensitive: the shifted-energy family saved 25% for query-conditioned schedules; zero-query cases saved 50% across the two selected queries; the other families acquired all coordinates.

These logical savings omit the required index scan. The shared candidate-norm index scanned all 9,662,464 candidate coordinates once and occupied 9,662,464 bytes. With only two query IDs exercised per frozen population, index construction erased the logical scan reduction. Median certificate-loop time was 1.83 ms fixed, 1.77 ms query-energy, and 2.94 ms decision-conditioned, against 0.337 ms median exact scan. The decision schedule's extra ambiguity ranking did not pay for itself. The mmap address-page footprint is reported separately in the raw receipt; physical page faults and storage bytes read were not available from the sampler.

### Bitplanes and direct compressed computation

All 28 bitplane representations were exactly decodable. For nonzero query controls, every membership and ordering certificate required all 13 planes, so reconstruction was not avoided. The four zero-query certificates needed no planes, and exact scores remained a separate request. Across all fixtures, the packed payload occupied 15,701,504 bytes while the authoritative candidate arrays occupied 38,649,856 bytes; both were retained, so these bytes overlap in the storage accounting. Median direct compressed score computation was 4.07 ms versus 0.182 ms for exact scan; median progressive certificate evaluation was 10.23 ms. A smaller payload did not imply a faster certified decision.

### Compatible bound intersection

For all 151,424 candidate records across role fixtures, V03 intersected block-unseen and bitplane bounds only after checking identical source hash, generation, units, and score contract. The independent Python verifier recomputed the intersections and found zero invalid or mismatched deliveries. This closes a review gap in V02; V02 remains preserved as a prior complete pass without live intersection.

### Differential form

All center/residual scores reconstructed exactly on source. Shared-center residuals were smaller than heterogeneous controls, but the fixed `i16` residual codec produced the same 0.625 representation/raw byte ratio regardless of that correlation. Group 16 reduced center overhead and increased residual magnitudes in shared-center fixtures. At STRESS, group-8 query scoring was about 1.1–1.2× direct exact scan, before construction costs. The largest pairwise metadata comparator at STRESS would be 1,073,676,288 bytes; it is a theoretical comparator only, not an allocation or experiment arm.

### Population coverage

Every box certificate covered a contiguous, nonoverlapping full candidate range and matched the frozen generation and source SHA-256. Across 595 boxes, 81 were pruned; all were from zero-query controls. Every nonzero STRESS query refined all 64 boxes. Overall median box query time was 1.92× exact scan, before considering that box construction reads the population. The exact zero-query ID shortcut is simpler and cheaper.

### SIMD and numerical edge controls

On these bounded integer dot products, 28 `wide::f64x4` comparator arms matched the `i128` exact score for every candidate. Median SIMD/scalar kernel time ratio was 0.479. This is a host-specific microbenchmark on small bounded inputs, not evidence of a general numerical or end-to-end advantage. The exact-dyadic control preserved the distinction `1` vs binary64 left-fold `0`. Nonorthogonal, subnormal, overflow, NaN, deterministic tie, coverage-staleness, cancellation, and exact-fallback controls are retained in tests and receipts.

## Resource frontier

The build target was `D:\abyss-gf04-target-20261212`; `G:` had 245,760 bytes free and was reserved by another campaign, so it was not used. Release execution took 5.184 seconds wall / 4.906 seconds CPU. The monitored process peak working set was 54,759,424 bytes under the 268,435,456-byte gate. Rust evidence output was 15,873,820 bytes. `PeakVirtualMemorySize64` was 4,403,834,880 bytes; the cap was a working-set and input-allocation guard, not a Windows Job Object virtual-memory cap. Physical page-fault and disk-I/O counts were unavailable. Input hashing warmed the mapped files before timing; no cold-cache result is claimed.

The full workspace regression suite passed 52 tests. The exact command, Cargo dependency changes, build target, and guarded run are recorded in the engineering receipt.

## Admission decision

**Scientific qualification remains HOLD.** Retain the exact integer scan and GF-01 exact dyadic checker as references. Keep block intervals, signed bitplane bounds, differential residual form, complete coverage boxes, and compatible-bound intersection as scoped research instruments. Do not admit any progressive body on an efficiency claim from this run. The durable and falsifiable next step is an approved matched workload with enough repeated queries to amortize index construction and with physical read accounting; that is separate research, not evidence inferred here.

See [the contract](../contracts/PROGRESSIVE-CONTRACT-GF04-V01.md), [hypothesis crosswalk](../results/GF04-HYPOTHESIS-CROSSWALK-V01.json), [independent parity receipt](../results/gf04-v03/GF04-INDEPENDENT-PARITY-RECEIPT-V01.json), [metrics summary](../results/GF04-METRICS-SUMMARY-V01.json), and [scientist handoff](SCIENTIST-HANDOFF-GF04-V01.md), and [V03 verifier retry log](../results/gf04-v03/INDEPENDENT-VERIFIER-RETRY-LOG.md).
