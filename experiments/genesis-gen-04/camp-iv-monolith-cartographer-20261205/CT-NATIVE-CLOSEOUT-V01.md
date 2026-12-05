# MONOLITH IV-G3B Cartographer — Native CT1 Closeout V01

**Classification:** developmental, descriptive comparison  
**Prior authorization:** `MONOLITH-IV-G3B-CARTOGRAPHER-V01` (separate earlier Owner GO)  
**Treatment:** CT1, sequential channel-specific Elias–Fano document ordinals  
**Status:** completed as a standalone native Cartographer experiment; not part of the later Twin Expeditions directive

## Scope reconciliation

This result records the native CT1 work that was already completed under the earlier Cartographer commission. The subsequent Twin Expeditions directive authorizes Quicksilver and offline Cartographer preparation, while reserving native Cartographer treatments for a later commission. Accordingly, these CT1 results remain a separate append-only research run: they are not merged into or represented as Quicksilver evidence, and no further native Cartographer treatment is undertaken under the Twin directive.

The pre-existing Quicksilver expedition already completed the Q0/Q1/Q2 direct-impact-palette comparison and offline Cartographer atlas. Its current Worker Library record was independently read back as proposed evidence at:

`research:run:genesis-camp-iv:quicksilver-cartographer-offline-20261204-v03:a001`

The readback reports 89 linked artifacts, graph revision 7545, `authority_status=proposed`, and `metadata.status=succeeded`. This is the already completed Quicksilver experiment, not a registration of the native CT1 work below.

## CT1 representation and exactness

CT0 is inherited Quicksilver Q0: compacted P2 with raw internal document ordinals and raw impact bits. CT1 replaces internal ordinals only for the lexical and stem channels with contiguous channel-specific Elias–Fano structures and a sequential cursor aligned to canonical posting traversal. Impacts, P2 positions, score arithmetic, canonical order, and external source correspondence remain unchanged. Alias, morph, and compound channels retain raw ordinals. No restart directory, document reordering, impact compression, or combined treatment was added.

On SCALE100K mixed, seed 102, 100,000 documents, source SHA-256 `76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef`:

- The inherited verify-only golden contract passed **7,120 checks with zero mismatches** for both CT0 and CT1.
- Against the independently read predecessor streams, both arms reproduced **5,978,134 serialized posting records** and **5,894,854 occurrence records**, with zero mismatches and the exact inherited record digests.
- CT1 passed 51 library tests in the ordinary feature set and 63 with the `ig01m_instrument` feature.
- The verified source/candidate trees and clean binaries are bound in `receipts/CT-05-TIMING-LOCK-V01.json`.

These checks establish exactness for the frozen logical population and tested native contract; they do not establish arbitrary external-ID behavior or every possible persistent-generation responsibility.

## Retained-memory measurement

The same counting allocator and generated corpus measured:

| Arm | Retained engine allocation | Construction peak extra allocation |
|---|---:|---:|
| CT0 | 124,934,874 B | 445,480,940 B |
| CT1 | 101,828,778 B | 422,374,844 B |

CT1 reduced measured retained allocation by **23,106,096 B (18.49%)**. The CT1 component report includes EF descriptors, packed lower/upper words, and raw fallback lists. The metric is allocator-live engine memory, not a theoretical payload estimate or whole-process resident set. No full-index decompression is used in the query path.

## Locked clean timing

The protocol and output identities were frozen before clean timing. Six alternating paired blocks were executed for each principal workload. All 12 pairs had exact output/menu-delivery and ranked-candidate fingerprints.

| Workload | Metric | Median CT1/CT0 ratio | Block range | Frozen margin | Median screen |
|---|---|---:|---:|---:|---|
| SCALE100K | p50 | 1.3912× | 1.0387–1.5880× | 1.10× | Miss |
| SCALE100K | p95 | 1.4627× | 1.3035–1.8164× | 1.10× | Miss |
| SCALE100K | p99 | 1.3333× | 1.2120–1.7016× | 1.20× | Miss |
| LONGPROSE | p50 | 1.0308× | 1.0170–1.0594× | 1.10× | Pass on this small workload |
| LONGPROSE | p95 | 1.0397× | 1.0194–1.0547× | 1.10× | Pass on this small workload |
| LONGPROSE | p99 | 1.0743× | 0.9284–1.1707× | 1.20× | Pass on this small workload |

SCALE100K shows a material access cost despite exact outputs and lower memory. The 101-section / 36-query LONGPROSE result is small and does not establish general latency transfer. No extra repetitions, workload changes, or post-outcome tuning were performed.

CT-01 diagnostic access anatomy found 838 selected posting-list openings and 17,032,780 identifier visits over 160 diagnostic queries; the instrumented native query path used no select, seek, or membership operation. CT1's sequential decoder is therefore the tested operating path. This is access evidence, not causal proof that EF alone explains all measured latency.

## Resource, deviations, and limitations

All builds, tests, diagnostics, and workload invocations were supervised. Across the 51 ledgered invocations, cumulative supervised execution was **876.34 s**. Maximum observed Job Object commit was **588,267,520 B** under the verified 4 GiB limit; maximum sampled disk growth was **762,434,148 B**; maximum per-invocation sampled output growth was **180,713,499 B**. No supervisor stop trigger occurred. Nine nonzero attempts (including early build/fixture/summary-lock workflow failures) remain in the append-only ledger and were not overwritten; they did not alter the frozen workloads or clean timing matrix.

The CT0/CT1 allocation and exact-stream diagnostics emitted P2-header sidecar files in the D: output root. Those large local-only files remain at their original paths and are not copied into the Library artifact set; their generated reports and identities are retained. No protected corpus or sealed holdout was accessed.

## Disposition

**`SUPPORTED_MEMORY_SPECIALIZED` within the measured developmental domain; general-purpose access rescue not demonstrated.** CT1 establishes a measured exact memory reduction, but misses the frozen SCALE100K latency margins. The LONGPROSE sample is too small to support a broad latency claim. Preserve CT0 and CT1 as separate experimental profiles; do not merge CT1 into Quicksilver, claim production suitability, or infer that an offline Elias–Fano payload model predicts complete engine cost.

The result is registered as its own proposed `research:` run. The Quicksilver V03 record remains unchanged. The Twin Expeditions mission reuses the already completed Quicksilver work and its registered offline Cartographer atlas; native Cartographer work remains separate pending its own future commission.

## Evidence bindings

- Preflight: `CT-00-FOUNDATION-PREFLIGHT-V01.md`
- Timing protocol: `CT-05-TIMING-PROTOCOL-V01.md` and `CT-05-TIMING-PROTOCOL-ADDENDUM-V01.md`
- Pre-timing lock: `receipts/CT-05-TIMING-LOCK-V01.json`, SHA-256 `2dd543db9f724b367a8374652b921a287bc8c5661c1730f3fb13fbf36ccc218b`
- Timing summary: `receipts/CT-05-TIMING-SUMMARY-V01.json`, SHA-256 `0ca8ba05cd005ccc9bbdc6518bec1531e34e8654caa8b843412738ea6cd1697e`
- Raw six-block output JSON and per-invocation logs: `evidence/raw/timing/`
- Source and binary identities: pre-timing lock; CT1 source tree SHA-256 `b7011582d05a47ee1dcddf48bb5ad035a391bad2c84acc2ea01450383039bb7e`
- Resource ledger: `receipts/CT-RESOURCE-LEDGER-V01.jsonl`
