# MONOLITH IV-G3 · The Alchemist — Developmental Closeout V01

**Directive:** `MONOLITH-IV-G3-ALCHEMIST-V01`  
**Disposition:** `SUPPORTED_MEMORY_SPECIALIZED` on the tested SCALE100K population; **not** qualified as a general-purpose replacement.  
**Authority:** Owner GO; developmental research only.

## Result

The selected A1-P representation—one exact channel-global `u32` bit-pattern dictionary, term-local palettes of global IDs, and packed local posting codes—preserved the tested posting/occurrence records and query outputs while reducing compacted P2 retained engine allocation from **103,754,092 B** to **83,433,406 B** on SCALE100K mixed (100,000 documents, seed 102). This is **20,320,686 B / 19.59%** less retained allocation. The impact representation itself fell from **23,579,416 B** to **3,256,810 B**; these values remain exact IEEE-754 bit patterns, not quantized floats.

The candidate failed the frozen general-purpose latency margins. Across six paired release blocks, the median of paired p50 ratios was **1.424×**, p95 **1.563×**, and p99 **1.540×** (allowed 1.10×, 1.10×, 1.20×). The measured output and top-32 candidate fingerprints matched in all six blocks. The memory gain therefore supports a **memory-specialized** option with a clearly declared access-cost tradeoff, not a default serving replacement.

## Scientific evidence

- The atlas counted **5,894,854 logical posting/impact values** and **83,280 term descriptors**. The **5,978,134** serialized posting records reconcile as descriptors plus logical postings; the excess is not extra impacts.
- Channel-global cardinalities were 6,770 lexical patterns across 5,489,941 values; 4 alias patterns across 5,009; 255 stem patterns across 389,886; and 4 compound patterns across 10,018. Channel-local conditional entropy is much lower than lexical global entropy, motivating palettes rather than independent per-term dictionaries.
- The independently checked ordered posting stream matched exactly (5,978,134 records; SHA-256 `eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe`); the occurrence stream matched exactly (5,894,854 records; SHA-256 `82fc377f6c6df792e5e1e6bbbce7ff01561a8d692ba2399404db94ec10d38552`). Codec tests cover arbitrary bit patterns and malformed/truncated encodings. The 36-query LONGPROSE P2 and palette traces matched in every non-timing field, including menu, packed IDs, counters, and access events.
- Document IDs are strictly increasing within every posting list. The 58 observed zero gaps all arise from first external document ID 0 under the `current - previous` convention initialized at zero. There were no duplicate IDs, nonmonotone steps, or formula mismatches.
- Candidate construction requested 3,421,078,321 bytes over 42,476,345 allocations and had a 429,357,927 B peak extra allocation; P2 requested 3,328,625,003 bytes over 42,087,971 allocations and peaked at 445,480,940 B. Thus candidate transient requested allocation increased, while measured peak extra allocation fell by 16,123,013 B. The component census leaves 10,620,184 B unattributed versus measured capacity; this residual is reported, not assigned to the codec.
- The isolated library unit suite passed **61/61** when run serially. An earlier parallel run had one pre-existing process-global counter race; that failed attempt is retained in the resource ledger and the serial rerun passed.

## Scope and limits

The channel-global, per-term dictionary, XOR, run-length, and block analyses are economic models, not all implemented candidates. Only A1-P was implemented, as selected before clean native timing. No document-ID codec, navigation treatment, restart directory, or combined treatment was introduced. No protected population was used.

The inherited 7,120-check P2 golden result remains **7,120/7,120 historically**; its harness and input bundle were unavailable in this source tree and were not rerun. This closeout instead binds exact record-stream comparisons, codec controls, and native retrieval fingerprints for the tested workloads. P1/R0 cross-layout equivalence remains unresolved. The evidence does not establish broad external generalization, nor does it establish that the slower palette is acceptable for latency-sensitive use.

**Timing-protocol deviation:** one diagnostic timing pilot preceded the frozen six-block protocol. The pilot was disclosed and used only to optimize the same decoder implementation; the clean paired blocks followed the frozen workload, order alternation, telemetry-off conditions, and acceptance margins. Because the margin was written after that pilot, the six-block latency-margin comparison is developmental rather than a fully preregistered qualification.

## Durable lineage

The detailed hash and resource index is [ALCHEMIST-ARTIFACT-INDEX-V01.json](ALCHEMIST-ARTIFACT-INDEX-V01.json). The exact 52-file source inventory is [ALCHEMIST-SOURCE-MANIFEST-V01.json](ALCHEMIST-SOURCE-MANIFEST-V01.json), and the internal-memory layout and failure semantics are in [ALCHEMIST-REPRESENTATION-CONTRACT-V01.md](ALCHEMIST-REPRESENTATION-CONTRACT-V01.md). The executable source remains isolated at `source-p2-reference`; predecessor artifacts and all failed attempts remain unchanged and preserved. The complete supervised resource ledger is mirrored under `receipts/resource-ledger.jsonl`; the D: output directory retains raw runs, traces, binaries, and sidecars.

## Next frontier

Retain A1-P as a bounded memory-specialized candidate. The most defensible next independent treatment is to improve direct lookup inside the already selected exact palette representation (or to evaluate an aligned local-code variant under a separately frozen contract), while preserving the current candidate and the six-block timing result. Do not combine this with document-ID compression or navigation before independent measurements.
