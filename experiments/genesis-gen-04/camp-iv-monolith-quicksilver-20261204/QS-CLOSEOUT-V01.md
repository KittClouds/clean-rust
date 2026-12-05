# MONOLITH IV-G3 · Quicksilver & Cartographer Offline Preparation

**Directive:** `MONOLITH-IV-G3-QUICKSILVER-V01`  
**Classification:** Developmental scientific research  
**Disposition:** Q2 is exact and memory-specialized; general-purpose access rescue is not demonstrated. Cartographer is offline-only; no document-ID codec was implemented.

## Executive result

Q2 replaced A1-P's term-local-to-global dictionary indirection with direct term-local exact `u32` impact palettes. On the frozen SCALE100K seed-102 source, it preserved the tested exact record and retrieval behavior and retained **98.3323%** of Alchemist's measured P2-to-A1-P memory saving. The measured post-capacity engine was **83,772,287 B**, 338,881 B larger than Q1/A1-P and 19,981,805 B smaller than Q0/compacted P2.

The direct palette did **not** establish a general-purpose latency rescue. The six-block SCALE100K median Q2/Q0 ratios were 1.2326× p50, 1.3638× p95 and 1.3665× p99, outside the inherited margins. LONGPROSE medians were nearer Q0, but block ranges were wide and p99 was unstable. Q2 is retained as an exact, compressed, memory-specialized experimental profile; Q1 remains the smaller compressed reference. No production integration or promotion is implied.

The offline Cartographer atlas reconciles all 5,978,134 posting-sidecar records against the inherited exact ordered stream and both distribution artifacts. It identifies a modeled per-list adaptive payload of 6,905,175 B versus 23,579,416 B raw `u32` identifiers, but that model excludes real access accelerators and complete-engine costs. Native document-identifier compression remains untested and unauthorized by this directive.

## Frozen identity and inheritance

- Isolated source: `C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-monolith-quicksilver-20261204`.
- Build/output root: `D:\genesis-monolith-quicksilver-20261204`.
- SCALE100K population: seed 102, 100,000 documents; verified source SHA-256 `76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef`.
- Frozen ordered posting stream: 99,937,567 B; SHA-256 `3272bc94ea2492b811f6f54cf9417d21c5209842f73a4a8ec01463a4f078345e`; ordered record SHA-256 `eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe`.
- Frozen occurrence stream: 5,894,854 records; ordered record SHA-256 `82fc377f6c6df792e5e1e6bbbce7ff01561a8d692ba2399404db94ec10d38552`.
- LONGPROSE sections and query SHA-256 values are bound in the timing protocol and raw outputs.
- The Alchemist, Navigator & Scrooge, A003, and canonical GENESIS trees were not modified. The Q2 source is an isolated copy.

### Inheritance reconciliation

The predecessor preflight transcription contains a two-character source-digest transposition. The rebuilt source identity, sidecar header, Q0/Q1/Q2 result files, and exact-record comparison agree on the digest above. The historical transcription is preserved; it was not rewritten.

The inherited 7,120-check golden harness and its inputs were present and compatible. The final Q2 release executable reported **7,120 checked, 0 mismatches**. This verifies that frozen golden contract, not every conceivable engine behavior or arbitrary external-ID population.

The reported 10,620,184 B “unattributed vs capacity” value was not a same-state residual: it subtracts Q2's post-capacity component sum (83,768,822 B) from its pre-capacity allocator-live count (94,389,006 B). After capacity treatment, allocator-live memory was 83,772,287 B, leaving a **3,465 B** difference from listed component capacities. That small same-state difference remains unattributed; neither value is treated as removable memory.

The serialized posting count reconciles exactly as 83,280 term descriptors plus 5,894,854 logical postings = 5,978,134 records. Term descriptors carry list-level metadata and are not additional impact values.

## QS-01 · Native numerical-access anatomy

The clean diagnostic workload used 160 measured queries after 32 warmups. Instrumented Q1 and Q2 each visited/decoded **17,032,780 postings** and initialized **838 term decoders**. Q1 recorded 17,032,780 local-palette-ID reads and 17,032,780 channel-global dictionary reads. Q2 retained the same posting visits and local-code widths, replacing those two dependent lookups with 17,032,780 direct palette reads.

| Local code width | Measured impact decodes |
| ---: | ---: |
| 0 | 1,137 |
| 1 | 20,004 |
| 2 | 115,891 |
| 3 | 823,864 |
| 4 | 6,540,430 |
| 5 | 9,531,454 |

Widths 4 and 5 account for 16,071,884 accesses (94.36%); constant-width lists account for 1,137 (0.0067%). These are query-weighted access counts, not merely storage-population frequencies. The evidence supports testing width-specialized extraction in a later, separately versioned treatment; it does not establish that such a treatment will improve latency. Constant-only specialization was not selected. Q4's temporary palette expansion and Q5 alignment were also not implemented: no evidence justified adding another state/representation before measuring the direct-palette treatment.

The counter build's median was 1.748× the clean Q1 median, with larger p95/p99 inflation. Therefore instrumented timings are diagnostic only and were excluded from the confirmation matrices. Q1/Q2 output fingerprints matched between counter and clean executions.

## QS-02 · Q2 representation and exactness

Q2 stores one contiguous array of exact term-local `u32` patterns, 16-byte term metadata (`code bit offset`, palette offset, posting count, palette length, code width, flags), and a contiguous packed local-code stream. Decoding returns the original `u32` bits; the existing `f32::from_bits` and scoring/accumulation path remains unchanged. It adds no cross-query cache or query-local expansion.

Evidence:

- Q2 release library suite: **55 passed, 0 failed**. Focused direct-codec controls cover arbitrary bit patterns, signed zero, subnormals, infinities, NaN payloads, singleton/empty lists, packed tails, invalid local IDs, truncated code streams, mismatched counts, invalid palette/width metadata and overflowing code offsets.
- Final native golden replay: **7,120 / 7,120**, zero mismatches.
- Independent ordered-record comparison: postings exact, 5,978,134 records, SHA-256 `eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe`; occurrence records exact, 5,894,854 records, SHA-256 `82fc377f6c6df792e5e1e6bbbce7ff01561a8d692ba2399404db94ec10d38552`.
- Q0/Q1/Q2 clean query fingerprints were identical in all blocks for both measured populations.

The candidate is built in memory from the bound source; it is not a serialized persistent generation. A persisted-generation binding contract is therefore not established by this flight. Existing supported/unsupported configuration behavior remains governed by the frozen native harness and its tested domain.

## QS-05 · Measured computational economics

All three arms were rebuilt from one isolated source tree, locked dependencies, release profile and source digest. Retained bytes below are measured allocator-live engine counts after exact-capacity treatment.

| Arm | Representation | Retained bytes | Impact representation bytes |
| --- | --- | ---: | ---: |
| Q0 | Compacted P2, raw impacts | 103,754,092 | 23,579,416 |
| Q1 | Alchemist A1-P hierarchical palettes | 83,433,406 | 3,256,810 |
| Q2 | Direct term-local exact palettes | 83,772,287 | 3,595,828 |

Q1 saves 20,320,686 B relative to Q0. Q2 saves 19,981,805 B and retains 98.3323% of Q1's Q0-relative saving, exceeding the preferred 90% memory-preservation screen. Against Q1, Q2 costs 338,881 B more total retained memory (about 0.41% of the engine). Its impact-component increase is 339,018 B; the 137 B difference reflects other measured components/accounting.

Q2's modeled component capacity was 83,768,822 B versus 83,772,287 B allocator-live after compaction. Construction requested 3,336,410,527 gross bytes across 42,393,062 allocation calls; peak extra allocation was 414,935,072 B. These are construction economics, not retained bytes. No query-local expansion allocation is present in Q2.

### Clean paired timing

The frozen protocol used six rotated paired blocks, same inputs and plans per block, clean release builds, and separate construction/cold activation from warm query latency. Values below are medians and min–max ranges of six **within-block ratios**. Full per-block samples and fingerprints are preserved in the raw JSON artifacts.

| Population | Ratio | p50 median [range] | p95 median [range] | p99 median [range] |
| --- | --- | ---: | ---: | ---: |
| SCALE100K | Q1 / Q0 | 1.0845 [0.9315–1.4160] | 1.3442 [1.1187–1.6708] | 1.3819 [1.1145–2.0163] |
| SCALE100K | Q2 / Q0 | 1.2326 [0.7960–1.4647] | 1.3638 [1.0446–1.7100] | 1.3665 [1.1399–1.9380] |
| SCALE100K | Q2 / Q1 | 1.0469 [0.8545–1.3844] | 0.9749 [0.8425–1.4111] | 0.9377 [0.7245–1.3461] |
| LONGPROSE | Q1 / Q0 | 1.0033 [0.9245–1.1480] | 1.0442 [0.9661–1.2406] | 0.9435 [0.6392–1.2952] |
| LONGPROSE | Q2 / Q0 | 1.0386 [0.9371–1.1751] | 1.0320 [1.0084–1.1553] | 0.9145 [0.8131–1.4069] |
| LONGPROSE | Q2 / Q1 | 1.0142 [0.9731–1.1955] | 0.9694 [0.9313–1.0722] | 0.9737 [0.8564–1.3732] |

SCALE100K Q2 misses the p50/p95/p99 margins relative to Q0. Q2's p95/p99 median ratios versus Q1 are below 1, but their six-block ranges include substantial regressions, while p50 is slower in the median. LONGPROSE has 36 unique queries repeated five times per block; the p99 ranges are not a stable tail estimate. Overall latency interpretation: **no general-purpose rescue established; no post-outcome repetitions added**. Lower decoded indirection counts are observed; latency improvement is not established as a reliable causal outcome.

## QS-06 · Cartographer offline atlas

The parser streamed the existing frozen ordered sidecar, validated its file and record hashes, and independently matched every per-term gap histogram and channel aggregate. It did not regenerate the population or access protected material.

| Channel | Postings / lists | Zero gaps | Raw u32 B | VByte + 8 B/list | Per-list adaptive modeled B |
| --- | ---: | ---: | ---: | ---: | ---: |
| lexical | 5,489,941 / 51,082 | 54 | 21,959,764 | 8,074,516 | 6,019,152 |
| alias | 5,009 / 4,874 | 0 | 20,036 | 53,150 | 20,036 |
| morph | 0 / 0 | 0 | 0 | 0 | 0 |
| stem | 389,886 / 17,576 | 4 | 1,559,544 | 918,923 | 825,915 |
| compound | 10,018 / 9,748 | 0 | 40,072 | 106,300 | 40,072 |
| **Total** | **5,894,854 / 83,280** | **58** | **23,579,416** | **9,152,889** | **6,905,175** |

Every zero gap is the first document ID zero under the existing delta convention initialized at zero; all subsequent IDs in each list were strictly increasing. No duplicate IDs or nonmonotone steps were observed. In this SCALE100K generator, passage external ID equals input ordinal because source construction assigns `id=i` and the engine stores the input-document ordinal. This identity is established only for seed 102; arbitrary input ordering/external IDs remain unqualified. The identity mapping is a separate modeled 800,000 B at `u64` and is not charged as recovered posting payload.

Aggregate exact payload models (all include stated list/block metadata, but not complete-engine directories, select accelerators, allocator overhead, rank/select structures or measured access costs): raw u32 23,579,416 B; VByte 9,152,889 B; block gap packing 9,493,940 / 8,652,797 / 8,325,781 / 8,212,092 B for blocks 32/64/128/256; global-universe Elias–Fano 7,106,216 B; local-span Elias–Fano 7,388,571 B; partitioned Elias–Fano 9,180,748 / 8,191,307 / 7,751,426 / 7,550,574 B for blocks 32/64/128/256; per-list modeled adaptive lower envelope 6,905,175 B. A local bitmap over each list's span costs 780,329,233 B; one global-universe bitmap per term costs 1,041,000,000 B. These are payload economics, **not** a native implementation or a complete memory saving claim.

## Negative evidence, limits, and handoff

- Q2's extra direct palette bytes did not recover dependable SCALE100K latency; a smaller decoder or specialized width path remains a distinct hypothesis, not a result.
- No Q3, Q4 or Q5 treatment was implemented; the selection and access evidence are recorded above. No document-ID compression, posting reorder, quantization, approximation, score change, protected evaluation, or production integration occurred.
- Cartographer's exposed stream contains external IDs; internal ordinal identity is established only through the seed-102 source/runtime construction evidence. Native sequential/selective/seek economics and complete mapping costs need their own authorized implementation experiment.
- Elias–Fano models omit select acceleration; adaptive selection is an offline lower envelope and not an executable selector. No modeled savings are presented as measured.
- Failed attempts remain preserved in `receipts/resource-ledger.jsonl` and the indexed logs: one early Q1 path invocation, an initial malformed-unit test, the first LONGPROSE helper compile, two parser-format attempts, and the first executable-sealing build missing the census instrumentation feature. Each was repaired or superseded; no failed result was overwritten.
- Aggregate supervised execution through final binary sealing: see the append-only resource ledger. The supervisor enforced a 4 GiB Windows Job Object memory ceiling. Sampled disk and diagnostic-output thresholds were early-stop safeguards, not hard quotas; no stop trigger occurred.

**Disposition:** Q2 `SUPPORTED_MEMORY_SPECIALIZED` within the verified development domain, not a general-purpose access rescue. Q1 remains the more compact compressed reference. Cartographer receives an evidence-grounded offline atlas only. The next scientific treatment may test a separately versioned width-specialized Q2 decoder or an exact native document-ID codec, but this flight does not authorize either implementation or any engineering integration.

## Durable evidence

The source/executable hashes, data hashes, output paths, and Library receipts are bound in `QS-SOURCE-MANIFEST-V01.json` and `QS-ARTIFACT-INDEX-V01.json`. Raw measurements are mirrored under `evidence/raw/`; the large inherited source sidecars remain at their original D: paths and are identified by exact hashes. Registration uses metadata-only retention.
