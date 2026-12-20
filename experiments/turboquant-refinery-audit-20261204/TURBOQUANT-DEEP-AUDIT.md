# TurboQuant refinement proposal — deep implementation audit

**Audit date:** 2026-12-04  
**Status:** AI-only implementation and evidence review; proposed research evidence  
**Scope:** The attached “TURBOQUANT · The Uncut Diamond” proposal, current `phoenix-turboquant` source, and the current II-02A/II-02B artifacts.  
**Not performed:** No source edits, test run, benchmark, new replay, model load, production access, deployment, or authorization decision.

## Executive finding

The proposal has a sound separation of concerns: preserve the incumbent, distinguish equivalent optimizations from changes to numerical behavior, and keep kernel work separate from disk-locality or graph-acquisition work. Its factual opening needs correction, however. TurboQuant has already undergone substantial, staged optimization work. The current package contains handwritten AVX2 search kernels, reusable scratch, Rayon dispatch, multiple top-k paths, phase telemetry, and allocation tests. The August 10–11 optimization records document measured kernel, top-k, batching, and dispatch changes. The December 4 II-02A and II-02B work then re-audited the kernel and tested a bounded persistence adapter.

There is no evidence of a single campaign formally organized under the proposed TQ-R00–R04 names. That is a valid reason to commission a *delta-controlled refinement campaign*, but not to describe the implementation as unrefined or start with a duplicate search-kernel microscope. The closest useful unmeasured code-level opportunity found in this audit is construction-time peak memory and serial data movement in `encode_vectors`; it is a hypothesis for an experiment, not an established hotspot.

**Decision:** retain the proposal’s research structure, replace “first refinement expedition” with a source-bound delta audit, reuse the existing II-02A/II-02B results as parents, and authorize no new experiment from this review alone.

## Evidence boundary

### Inspected directly

- Current source under `rust-native/phoenix-spikes/phoenix-turboquant/`, including encoding, rotation, codebook, packed search, AVX2, exact reranking, mmap verification, artifact publication, contract tests, and allocation tests.
- The proposal attached by the user. It is treated as a design document, not an execution grant.
- II-02A V03 source anatomy, scientific closeout, integration findings, and verification receipt.
- II-02B V05 scientific closeout, access anatomy, verification receipt, evidence manifest, and Library registration artifacts.
- Existing August optimization and frozen-gate reports in the TurboQuant package.
- The ICLR 2026 TurboQuant paper’s distinction between its MSE-oriented and inner-product-oriented constructions. [Paper](https://openreview.net/pdf/86df3c70aa9b7035c407e886e8238951a5d6ec23.pdf)

### Not established by this audit

This is not an independent replay of II-02A or II-02B, not a fresh performance qualification, and not a confirmation that old benchmark results match the present binary. The latest II-02A results are small synthetic fixtures; II-02B is a synthetic persistence candidate. Neither establishes semantic retrieval quality on production queries. No performance gain is attributed to the proposed encoder change.

## Audit of the proposal’s central claims

| Proposal claim or direction | Audit result | Consequence |
|---|---|---|
| “TurboQuant … succeeded on its first construction and never received its own refinement expedition.” | **Incorrect as a description of prior engineering.** The source tree contains staged optimization reports dated August 10–11, with profiler-led AVX2, top-k, batching, and threshold work. II-02A then performed a fresh source-bound anatomy and synthetic probe on Dec 4. | Recast TQ-R00 as a delta/coverage audit. Avoid repeating already measured work. |
| The incumbent is sophisticated. | **Confirmed.** The code uses packed 2/4-bit storage, deterministic orthogonal mixing, scalar/AVX2 lookup kernels, explicit serial/Rayon choices, reusable search scratch, several exact top-k strategies, and exact candidate reranking. | Freeze the current package as the incumbent; do not rewrite it wholesale. |
| The implementation is “TurboQuant.” | **Needs a precise qualifier.** The repository calls it TurboQuant-style and documents it as closest to the MSE path. It is not the paper’s `TurboQuant_prod` inner-product construction. The paper explicitly describes the latter as MSE quantization at one fewer bit plus a QJL-coded residual, designed for unbiased inner products. | Keep the local method named “TurboQuant-style MSE/length-corrected path” in comparisons. A paper-method implementation is an experimental algorithm change, not an equivalent optimization. |
| R00 should profile all search costs. | **Partly redundant.** Search already exposes phase timings, has serial/Rayon and top-k policy receipts, and has historical fixed-work profiling. II-02A rechecked the current kernel path. | Profile only missing dimensions first: encode/build peak allocation and time, current-source open/verification economics at scale, and any workload absent from the existing receipts. |
| R01 equivalent optimization is a valid lane. | **Strong design choice, with a contract detail to tighten.** Existing scalar/AVX2 tests assert ranking parity and bounded score difference; they do not define universal bitwise-score parity across kernels. | Freeze equivalence in separate terms: encoded bytes; row identity/order; score tolerance or exact score bits; and exact rerank results. Never promise one bitwise contract for all floating-point kernels without evidence. |
| R02 persistence is future work. | **Partly completed in II-02B V05.** SQLite remained authoritative; P1 full owned activation and P2 selective exact-row access were exercised. P2 returned 25% of exact numeric bytes but spent about 19–21 ms per query rehashing the full BLOB; it is not a latency optimization. | Reuse P1 as the bounded reference. Do not reopen P2 integrity design without a measured need and a separately qualified integrity contract. |
| R04 can prepare promotion. | **Still gated.** The repository’s reviewed benchmark report is not production traffic; its own readiness gate records zero audited production query-log rows and `blocked_missing_production_query_traffic`. II-02A/B did not change that. | No wiring, promotion, or production-readiness claim follows from this audit. |
| TurboQuant II should follow as a separate DiskANN/geography expedition. | **Good sequencing.** II-02A identifies generation identity and the file-backed-to-SQLite adapter boundary; II-02B tests bounded persistence without introducing another service. | Keep graph-guided acquisition outside the kernel comparison until a permitted workload shows a scan/locality bottleneck. |

## Current implementation anatomy

### Quantization and construction

`encode_vectors` validates finite `f32` input, computes a source norm in `f64`, normalizes, applies the deterministic two-round signed permutation/block-Walsh–Hadamard transform, quantizes with a generated normal-approximation Lloyd–Max table, and stores one scale per vector. Two and four bits are supported; dimensions must be multiples of eight. The implementation has explicit distribution and format limits in source and the II-02A report.

The present encoder first allocates row-major `row_codes`, then allocates the serving-layout `codes` array and copies every row/group into a transposed eight-vector block. The relevant source excerpt is:

```rust
let mut row_codes = vec![0u8; row_count * groups];
// ... parallel per-row rotation and quantization into row_codes ...
let padded_count = row_count.next_multiple_of(BLOCK_VECTORS);
let mut codes = vec![0u8; padded_count * groups];
for row in 0..row_count {
    let block = row / BLOCK_VECTORS;
    let lane = row % BLOCK_VECTORS;
    for group in 0..groups {
        codes[(block * groups + group) * BLOCK_VECTORS + lane] =
            row_codes[row * groups + group];
    }
}
```

Source: [`encode.rs`](../../rust-native/phoenix-spikes/phoenix-turboquant/src/encode.rs#L58-L117). This visibly creates two packed-code buffers during the transpose phase and performs the final transpose in one serial loop. Whether that dominates elapsed time or peak memory has **not** been measured in the reviewed evidence. Direct writes to disjoint eight-row output blocks are a plausible alternative, but must preserve deterministic bytes and worker-count parity.

The deterministic rotation and generated codebook are recreated on open and checked by contract hashes. The codebook source itself documents the normal approximation; the paper’s method and the local per-vector length correction are not interchangeable simply because both use rotations and scalar codebooks. [Codebook source](../../rust-native/phoenix-spikes/phoenix-turboquant/src/codebook.rs#L3-L8)

### Query scan and candidate selection

The serving representation is block-of-eight transposed packed codes. Query preparation rotates once and builds compact per-group lookup tables. The AVX2 code uses byte shuffles and 16-bit partial accumulators, then converts scores and applies a per-row scale; it avoids unpacking every vector into a temporary f32 vector. For example:

```rust
low_sum = _mm_add_epi16(
    low_sum,
    _mm_cvtepu8_epi16(_mm_shuffle_epi8(low_table, low_codes)),
);
high_sum = _mm_add_epi16(
    high_sum,
    _mm_cvtepu8_epi16(_mm_shuffle_epi8(high_table, high_codes)),
);
```

Source: [`compact.rs`](../../rust-native/phoenix-spikes/phoenix-turboquant/src/search/compact.rs#L336-L356). The rest of the path has scalar fallback, runtime AVX2 detection, reusable scratch, serial/Rayon execution, and a block-local exact top-k strategy. A stable total score ordering with corpus-row tie-break is explicit in [`search.rs`](../../rust-native/phoenix-spikes/phoenix-turboquant/src/search.rs#L103-L129) and final output sorting at [lines 593–609](../../rust-native/phoenix-spikes/phoenix-turboquant/src/search.rs#L593-L609).

Exact reranking is exact **within the candidate IDs supplied**; it cannot recover a true neighbor that fell outside the quantized top-64. This is an algorithmic recall ceiling, not a reranker bug. The quality gate therefore needs candidate recall and end-to-end task metrics, not just exact rerank parity.

### Persistence, integrity, and binding

The `.phxq1` open path maps the file read-only, bounds-checks sections, regenerates rotation/codebook contracts, hashes ID/code/scale sections, validates IDs/scales/padding, then exposes borrowed mapped views. That avoids a full application-side copy, but still reads and hashes the full sections on open; mmap is not a promise of zero-I/O activation. See [`index.rs`](../../rust-native/phoenix-spikes/phoenix-turboquant/src/index.rs#L164-L218) and [section verification](../../rust-native/phoenix-spikes/phoenix-turboquant/src/index.rs#L400-L433).

One integration detail deserves to be made explicit in future API contracts:

```rust
pub fn open(path: impl AsRef<Path>) -> Result<Self> {
    Self::open_expected(path, None)
}
```

`open_expected(path, Some(expected_authority))` checks the expected binding; `open(path)` checks the sidecar’s internal consistency but does not compare it to an independently supplied current embedding authority. Production or persistent callers that know the expected source generation should pass it explicitly. Section hashes and embedded authority fields provide integrity/consistency checks, not a digital signature or authorization proof.

The source also serializes the float scale section through native byte casts. II-02A explicitly limits the observed format contract to the tested little-endian x86-64 execution record; it does not establish cross-endian portability. The writer syncs the temporary file before rename, but the reviewed receipts do not establish power-loss durability. These are compatibility/lifecycle questions, not reasons to rewrite the search kernel.

## Recent evidence, kept within its bounds

### II-02A V03 — current-kernel anatomy and synthetic probe

The Dec 4 closeout reports 4,096 × 768 synthetic fixtures. Quantized top-64 contained the crate exact-f32 top-1 in 128/128 queries per width. For rows with an unambiguous independent f64 top-1, exact rerank recovered it in 95/95 queries per width. Reported average-of-case p50s at 4,096 rows were approximately 186 µs (2-bit), 290 µs (4-bit), and 351 µs exact; at 256 rows exact was faster. Only 32 queries per case and three repeats per query were used for the timing probe. These are descriptive results, not a performance qualification, and they do not test semantic quality or production query distributions.

II-02A closeout also records 20 TurboQuant crate tests passed, 4/4 harness tests, and 16/16 fresh-process output digests. Those are **reported receipts**; this audit did not rerun them.

### II-02B V05 — bounded persistence comparison

The Dec 4 V05 closeout reports bit-identical candidate identities/exact reranks for P0/P1 and P0/P2 on 16 synthetic queries at each width, plus 10/10 publication/lifecycle controls and the scoped regression tests. P1 is the simpler owned SQLite activation candidate. P2 returns 3,145,728 exact numeric bytes instead of 12,582,912 for the fixture, but rehashes the 12,976,512-byte exact BLOB for 17 batches per width (220,600,704 logical bytes hashed per width); acquisition costs roughly 19–21 ms per query. The authors explicitly do not promote P2 as a speed path. No production data, model, gateway, power-loss test, universal portability, or scale beyond the fixture was tested.

### Earlier optimization evidence

The August 10 optimization report records an initial 16,384-row packed scan of about 1.565 ms at 2-bit and 3.586 ms at 4-bit, followed by AVX2 lookup/accumulation improvements to about 0.35/0.67 ms for that scan phase, and parallel top-k changes. The August 11 block-local top-k report records fixed-work sweeps and rejected batch-4/8 routes. These are historical receipts, not fresh measurements in this audit. Their existence alone disproves “never refined,” while their age makes a bounded delta check reasonable.

## Risks and opportunities, ranked

### 1. Encode-time transient memory and serial transpose — **best next equivalence experiment**

Static inspection shows a row-major packed intermediate plus the final transposed packed buffer, and a serial final packing pass. Measure this before changing it. A prospective `TQ-ENC1` should compare the incumbent against direct block-layout construction on the same frozen inputs, dimensions, widths, and thread pool. Record elapsed encode time, peak temporary bytes/RSS with the metric defined, and exact `.phxq1` bytes/hash. Require byte-identical output and deterministic output under several worker counts for the equivalence lane. The experiment is not started or authorized here.

### 2. Candidate recall is the ceiling for exact reranking

Preserve top-64 candidate recall as a first-class quality measure. Exact reranking proves order inside the candidate set only. Any alternate bit width, quantizer, codebook, or LUT approximation belongs in the experimental lane, with frozen data/query cohorts and per-cohort recall/error, latency, and storage gates.

### 3. Source identity must be an expected input at activation

At a persistent or production boundary, use `open_expected` with the current pinned authority. Keep the distinction between self-consistent section hashes and an independently trusted expected generation. Do not treat BLAKE3 checks as authorization.

### 4. Format portability and malformed-input hardening

Before long-lived cross-platform artifacts are promised, define the endianness/layout contract for scales and `.phxe1` fields. A separate hardening pass should fuzz malformed headers and arithmetic boundaries; in particular, the format helper `align_up` uses unchecked addition, so checked alignment would make extreme malformed offsets fail explicitly. This is a static hardening lead, not an observed crash or a demonstrated memory-safety defect.

### 5. Persistence work is already bounded and has a negative result

Use II-02B P1 as the present reference. Do not repeat P2 unless a real memory target justifies it and a range-integrity strategy avoids whole-BLOB rehash amplification without weakening the authority contract.

### 6. Deployment remains blocked by workload evidence

The package’s frozen reviewed benchmark report is not production traffic and reports zero audited production query-log rows. The separate production workload/sidecar-lifetime gate remains outstanding. No amount of synthetic kernel optimization closes that gap.

## Revised campaign plan

1. **TQ-R00-D0 — Delta manifest and decision record.** Freeze the current source/package hashes and collect the existing August optimization, frozen-gate, II-02A V03, and II-02B V05 receipts. Mark every proposed question as already measured, partly measured, or open. Do not rerun the full search anatomy by default.
2. **TQ-R01-EQ1 — Encode layout/peak-memory comparison.** Only after a separately frozen authorization. Test the direct block-write alternative against the exact same incumbent. Require encoded-byte parity and measure peak temporary memory as well as time; do not assume the static allocation pattern is the bottleneck.
3. **TQ-R01-EQ2 — Search-kernel delta only if R00 finds a changed workload or unresolved phase.** Reuse the established fixed-work profiling style, tie rules, and per-width dispatch; keep new kernels isolated from the incumbent.
4. **TQ-R02 — Persistence delta.** Treat P1 as the current bounded reference and P2’s cost as a recorded negative. Any new selective-integrity mechanism is a distinct design and experiment, not a continuation that inherits P2’s correctness claim automatically.
5. **TQ-R03 — Numerical experiment lane.** If commissioned, evaluate a clearly specified method change (for example the paper’s product-oriented residual construction) separately from equivalent optimization. Freeze target workload, exact reference, bit budget, candidate recall, end-to-end quality, and cost before viewing results. Do not rename the local MSE/length-corrected path as the paper’s product method.
6. **TQ-R04 — Qualification.** Report synthetic, reviewed-benchmark, and production-query results separately. Keep production integration closed until a permitted, hash-bound production query workload and lifecycle policy exist and pass the current gate.
7. **TurboQuant II — Later.** Open only after the numerical/search baseline is stable and a real acquisition-locality workload shows that scanning is the bottleneck. Preserve one authoritative store and generation-bound identities.

## Smallest next decision

The next useful decision is whether to authorize **TQ-R01-EQ1**, a single encoder construction/memory experiment. It is concrete, source-motivated, and does not require changing numerical semantics or opening production data. If declined, the audit still stands: the incumbent is already extensively refined, and the proposal can be retained as a roadmap rather than treated as a diagnosis.

## Source excerpts and evidence references

- Current package: `rust-native/phoenix-spikes/phoenix-turboquant/README.md`, `Cargo.toml`, `src/encode.rs`, `src/rotation.rs`, `src/codebook.rs`, `src/search.rs`, `src/search/compact.rs`, `src/search/batch.rs`, `src/exact.rs`, `src/index.rs`, `src/format.rs`, `tests/contracts.rs`, `tests/allocations.rs`.
- Existing kernel optimization: `rust-native/phoenix-spikes/phoenix-turboquant/OPTIMIZATION-2026-08-10.md`, `BLOCK-LOCAL-TOPK-2026-08-11.md`, `PHYSICS-OPTIMIZATION-2026-08-11.md`, `THROUGHPUT-2026-08-11.md`, `PACKED-BATCH-2026-08-11.md`, and `FROZEN-GATE-2026-08-10.md`.
- Fresh anatomy: `experiments/memory-ascent-ii-02a-vector-anatomy-20261204/II-02A-SCIENTIFIC-CLOSEOUT.md`, `II-02A-VECTOR-ANATOMY.md`, `II-02A-INTEGRATION-FINDINGS.md`, `II-02A-VERIFICATION-RECEIPT.json`, and `II-02A-EVIDENCE-MANIFEST.json`.
- Persistence candidate: `experiments/memory-ascent-ii-02b-persistent-geometry-20261204/II-02B-SCIENTIFIC-CLOSEOUT.md`, `II-02B-ACCESS-ANATOMY.md`, `II-02B-VERIFICATION-RECEIPT.json`, `II-02B-EVIDENCE-MANIFEST.json`, and `registrations/readbacks/ii-02b-dev-v05.json`.
- External algorithm reference: [TurboQuant, ICLR 2026 paper](https://openreview.net/pdf/86df3c70aa9b7035c407e886e8238951a5d6ec23.pdf).

**Review label:** AI-only static audit with report-based evidence reconciliation. Library registration is proposed research evidence; it is not source verification, authority promotion, execution authorization, or deployment approval.
