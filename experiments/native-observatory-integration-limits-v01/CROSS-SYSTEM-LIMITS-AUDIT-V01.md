# Native Observatory · Chrysalis / First Breath / LongMemEval limits audit v01

Date: 2026-12-11
Disposition: source-and-report audit; no code, model, source corpus, benchmark, or live tool was changed or executed.

## Finding

The integrations are not yet the single path the request describes.

1. `incremental-fst` is already integrated into Pharos through `dragonfly-lev-chrysalis` and `pharos-lexicon`. It is not a normal dependency of ORRÆA Recall.
2. First Breath II-02D is a separate numerical organ with an existing synthetic three-organ consumer. That consumer's lexical layer is GENESIS `NativeIndex`, not Chrysalis.
3. The existing LongMemEval-S report is an ORRÆA five-arm Recall evaluation (A–E) using The Plug. Every arm disables the Pharos organ. It does not activate or query First Breath.
4. Therefore the current LongMemEval metrics cannot be used as First Breath activation evidence. Add a new versioned arm and preserve A–E unchanged.

## System map

| System | Current role | Proven connection | Missing connection |
|---|---|---|---|
| `incremental-fst` / Chrysalis | Mutable overlay over compact immutable FST; targeted exact/prefix lookup and checkpoint snapshots | Consumed by Pharos Dragonfly approximate lexical dictionary; standalone scoped qualification | Not wired into normal ORRÆA Recall, ORRÆNIX R02 public tool operations, or First Breath II-02D lexical provider |
| Genesis `NativeIndex` | Lexical retrieval and source-coordinate binding | Used by Memory Ascent's synthetic First Breath consumer; also used by ORRÆA contextual lexical recall | No tested FST replacement/augmentation parity |
| First Breath | Numerical retrieval with explicit activate/acquire/resolve/release lifecycle | Standalone and synthetic cross-organ qualification; small Pharos integrated activation/resource run | No LongMemEval arm; no direct ORRÆNIX R02 tool bridge |
| Pharos | Structural/lexical composition and optional external organ bridge | PH-06 synthetic job-contained assembly with source pin/permission checks | PH-06 does not qualify large FST or LongMemEval-scale First Breath lifecycle |
| ORRÆNIX Workbench R02 | Scoped remote workbench adapter, dynamically lists whitelisted native operations | 36-operation workbench reported in its README; arbitrary capability invocation excluded | No Chrysalis lexical candidate operation and no First Breath vector lifecycle tools |
| LongMemEval-S | 500 questions / 23,867 session records; ORRÆA Recall comparison | Five-arm A–E parity was reported against Block II; gold firewall runs after all predictions | No First Breath activate/acquire/resolve/release path |

## Qualified operating edges

### Chrysalis standalone

Inherited from `CHRYSALIS-PRODUCTION-CONTRACT.md` and `FIRST-FLIGHT-RELEASE-MANIFEST.json`:

- `incremental-fst` 0.1.0; Windows x86-64; Rust 1.96.0; default serde feature.
- At most 200,000 logical keys; key length at most 256 bytes; bulk calls at most 4,096 keys followed by explicit finish/rebuild.
- One serialized mutation owner, up to four readers.
- At 200,000 keys: full-range search held a shared lock about 210 ms; prefix search 0.21–0.39 ms for 302 hits.
- Mutation p99 24.8 µs; observed rebuild pause 1,077 ms; bulk-finish pause 1,336 ms.
- 30-minute sustain: zero errors, live ratio 1.000, throughput ratio 0.966; peak heap 55.7 MiB within the accepted 2 GiB ceiling.
- `mmap`, `pulse`, external FST import, cold-start/pagefile and non-Windows targets remain outside the scoped contract.
- Persistence belongs to the consumer; checkpoint base and buffer must be paired atomically and digest-verified before restore.

### Dragonfly over Chrysalis

The separate `dragonfly-lev-chrysalis` adapter admits queries up to 32 Unicode scalars, radius 0–2, and declares `Limits::ENVELOPE` of 20M automaton accept transitions and 10,000 results. Those are proposed engineering values, not measured performance guarantees. The transition limit does not bound scanning the mutation buffer. Matches are materialized before the result cap is applied. Results are ordered by key and report Complete/Incomplete; snapshot results carry generation/revision.

This means a response-size limit alone is not a complete memory bound for exposing approximate search in an agent tool. Targeted prefix and exact lookup are safer initial operations; approximate search needs its own bounded-materialization evidence.

### First Breath

Inherited from `FIRST-BREATH-NATIVE-CONTRACT.md` and `FIRST-BREATH-OPERATING-ENVELOPE.md`:

- 1–4,096 occurrences per generation; dimension 8–768, multiple of 8; row and query vectors must be finite and unit-normalized within squared-norm tolerance 1e-4.
- Supported quantization widths are 2 and 4 bits. One active generation per organ instance.
- `top_k` 1–128; shortlist depth up to 512. Approximate acquisition scans the entire active population, so `top_k` limits output, not computation.
- Refined results are exact only inside the compressed shortlist. Permission-filtered refined output is not guaranteed to be complete over the authorized population.
- Activation has a 256 MiB estimate/admission budget. The original scale probes did not enforce a Job Object. At 4,096 × 768 exact-backed 4-bit, estimated activation bytes were 28,409,856; measured activation runs were about 119–126 ms, with process working set up to 87.6 MiB. Release lowered but did not reset working set. Synthetic, one shared host.
- Generation ordinals are not durable source identities. Join on pinned source revision and byte interval; permission/currentness are rechecked for each acquisition and resolution.
- MCP can inspect, activate, search, resolve and release an already published generation; build/publish requires the native library/host path.
- The current sample consumer composes GENESIS lexical candidates, First Breath numerical hits and structural lineage. Structural neighbors carry no evidence bytes. Lexical candidates are filtered by the consumer before source reads.

### LongMemEval

The inspected source is `orraea-arena/src/longmemeval.rs` at ORRÆA commit `546bc2cc38bfc3f4963b1ded6c8b7c4127994b8f`.

- Workload: frozen cleaned LongMemEval-S, 500 questions (470 answerable and 30 abstention), 23,867 sessions.
- Five arms call ORRÆA `execute_recall`: contextual BM25F, Plug numerical, lexical+numerical, full cooperative, and context delivery. `enable_pharos_organ = false` for each arm.
- The harness launches the Plug embedding service, builds a separate ORRÆA database per question, and scores only after all predictions; gold is loaded post hoc. Preserve this firewall.
- Reported run used RTX 3080 CUDA and took about 899 seconds for evaluation. A–E retrieval parity with the prior Block II release was reported. These results are valuable frozen baselines but are not First Breath results.
- Arm E's delivered-hit loss was attributed to its five-item output cap (17 cases), not the byte/token caps. Preserve this finding when comparing any new delivery path.
- 23,867 sessions are across the suite, not one First Breath generation. The largest case population is not established by the report. A First Breath successor must count per-case occurrences before launching the embedder or allocating generations and refuse any case above 4,096.

## Integration path that avoids regression

1. **ORRÆNIX tools:** expose a narrowly whitelisted Chrysalis lexical-candidate operation backed by a retained immutable snapshot. Keep BM25F/GENESIS ranking unchanged. Preserve snapshot and completeness receipts; resolve candidate IDs through their real namespace/source registry. Do not enable generic `capability_invoke`. Forward First Breath's existing describe/inspect/activate/search/resolve/release operations through a separate explicit allowlist and pinned store configuration.
2. **Memory Ascent:** keep GENESIS lexical search and First Breath numerical retrieval as separate providers. Add Chrysalis as an independently measured optional candidate lane; never turn FST matches into canonical entities or replace score/order behavior without matched parity.
3. **LongMemEval successor:** preserve frozen arms A–E, source manifest and gold firewall. Add First Breath-specific arm(s) that build/publish an isolated per-case generation, activate it, run acquisition, resolve returned source intervals, and release. Report build, activation, search, source resolution and release separately. Direct native API and public MCP tool path should be checked against each other where both are under evaluation.
4. **Vector reuse gate:** reuse Plug session vectors only after checking exact producer/config identity, 768-D dimension, finite values and unit norm. First Breath rejects non-unit vectors; do not normalize silently. Count query-vector calls and any additional encoder work explicitly.
5. **Full-stack claim gate:** a First Breath-only LongMemEval arm qualifies only the numeric organ. A full Memory Ascent claim requires a separate arm running GENESIS lexical, First Breath numeric and structural context over the same pinned revisions.
6. **Performance gate:** separate activation-inclusive session cost from warm-query cost; measure snapshot open/reuse, allocator/process memory, source-byte resolution and per-case generation construction. The existing Chrysalis and First Breath isolated numbers do not predict combined performance.

## Preserved source references

- Chrysalis release: `C:\code land\clean-rust\experiments\chrysalis-first-flight-v01\`
- Pharos integration: `C:\code land\clean-rust\experiments\pharos-ph06-reborn-lighthouse-v01\`
- First Breath II-02D: `C:\code land\clean-rust\experiments\memory-ascent-ii-02d-native-vector-organ-v01\`
- ORRÆNIX R02 receiver: `C:\code land\orraea-grand-foundation-v01\experiments\orraenix-workbench-r02\NATIVE-OBSERVATORY-CHRYSALIS-RECEIVER-ADDENDUM-V01.md`
- Memory Ascent receiver: `C:\code land\clean-rust\experiments\memory-ascent-ii-02d-native-vector-organ-v01\FIRST-BREATH-LONGMEMEVAL-CHRYSALIS-RECEIVER-ADDENDUM-V01.md`

This is an engineering handoff, not a code integration or a claim of full-scale qualification.

