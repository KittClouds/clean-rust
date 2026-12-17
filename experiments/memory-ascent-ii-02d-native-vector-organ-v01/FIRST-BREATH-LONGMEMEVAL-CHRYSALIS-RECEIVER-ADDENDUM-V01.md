# Memory Ascent · First Breath, Chrysalis and LongMemEval receiver addendum v01

Status: additive intake for the next receiving work. The II-02D release, its source, receipts, and A–E LongMemEval results remain unchanged. No First Breath code or benchmark was run for this addendum.

## The current connection, exactly

- First Breath II-02D is a qualified-scoped numerical organ. Its synthetic `EvidenceConsumer` joins First Breath vectors with a GENESIS `NativeIndex` lexical layer and structural lineage.
- That consumer does not use `incremental-fst` or Dragonfly/Chrysalis.
- The 500-case LongMemEval-S harness in ORRÆA runs five existing Recall arms A–E through `execute_recall`. Its numeric path uses The Plug. All five arms set `enable_pharos_organ = false`.
- LongMemEval currently does not call First Breath `activate`, `acquire`, `resolve`, or `release`. Existing LongMemEval metrics are not First Breath operating evidence.
- The prior First Breath cross-organ result is a 12-topic synthetic exercise (60 numerical rows; 120 evidence checks). It is not a LongMemEval run.
- Pharos PH-06 separately exercised a small synthetic assembly with First Breath pin/permission checks under a 256 MiB Job Object: 1.876 s, 78,319,616 B peak job memory. This is not a 4,096-row First Breath plus 23,867-session LongMemEval benchmark.

## Limits to carry forward

### First Breath

- Maximum 4,096 occurrences per generation; dimension 8–768, divisible by 8; unit-norm validation tolerance 1e-4; quantization 2 or 4 bits.
- One active generation per organ instance. `top_k` is 1–128; refined shortlist depth is at most 512.
- Approximate acquisition scans the entire active generation; `top_k` limits returned results, not work.
- Refined results are exact only over the compressed shortlist. With permissions, the authorized refined set is not guaranteed to be a complete authorized top-k.
- Admission estimates a 256 MiB activation cap before activation. The original synthetic probes sampled below it but did not enforce it with a Job Object.
- At 4,096 × 768, exact-backed 4-bit estimate was 28,409,856 B; single-run activation was about 119–126 ms, approximate p50 about 65–78 ms, and sampled process working set reached 87.6 MiB. Release did not return working set to dormant baseline. These are synthetic, single-host observations.
- Permission/currentness are checked on each acquisition and resolution. Lexical candidates require consumer-side permission filtering before evidence is read. Generation ordinals are local coordinates; join only by source revision and byte interval.
- The MCP server can activate, search, resolve and release an existing generation; it cannot build or publish one. Build/publish stays on the native library/host path.

### Chrysalis

- Standalone accepted scope: Windows x86-64, Rust 1.96.0, default serde feature, at most 200,000 logical keys and 256 bytes/key.
- One serialized mutation owner; at most four concurrent readers; 4,096-key bulk batch followed by the required finish/rebuild call.
- Full-range search at 200k held a shared lock about 210 ms; prefix search measured 0.21–0.39 ms for 302 hits. Rebuild-triggering mutation reached 1,077 ms; bulk finish reached 1,336 ms.
- The Dragonfly approximate adapter is separately bounded to 32 Unicode scalars/radius 0–2. Its 20M transition and 10k-result values are proposed, not measured. Work does not cap mutation-buffer scanning, and results are materialized before the result cap.
- `mmap`, `pulse`, external FST import, cold start and other platforms are outside the accepted contract.
- Chrysalis lexical matches are candidates. They do not establish entity identity, provenance, semantic entailment, or source permission.

## Required LongMemEval successor

Do not edit the existing A–E harness or receipts. Add a versioned successor report and a new First Breath arm.

1. Preserve the frozen 500-case / 23,867-session workload, its source digest, the original A–E outputs, and the gold firewall. Gold remains unopened until every arm has completed.
2. Before starting the embedding daemon or allocating per-case generations, count sessions per case and reject any case exceeding 4,096 occurrences. The suite total (23,867) is not one generation; the current harness isolates each question into its own domain. Do not silently shard an oversized case.
3. Reuse cached 768-D Plug vectors only if their producer/configuration identity and unit-norm contract match the First Breath space. First Breath refuses non-unit inputs; it never normalizes them silently. Record any extra query-embedding calls separately.
4. For each admitted case, preserve the existing disambiguated session ID, exact UTF-8 payload, source revision, content digest and full byte interval. Build/publish its First Breath generation in the isolated case store, then execute activate → acquire → resolve each returned occurrence → release through the actual native First Breath API. If evaluating the public tool route, separately call the existing MCP operations; do not substitute a fake in-process mock.
5. Measure construction, publish, activation, approximate search, refined shortlist search, resolve, release, and first/warm query separately. Compare the same query vectors and case snapshots to the existing Plug arm. Report activation-inclusive per-case cost and retained residency, not only query latency.
6. Keep the original A–E metrics bit-identical. Report the First Breath arm separately, with generation identity, activation profile, completeness, permissions, admission refusals, timings and source-resolution counts. A failed/partial arm must not be omitted from the report.
7. Add a Chrysalis shadow lane on the same frozen cases, using only the already approved query/tokenization path. It records snapshot identity, candidate count, Complete/Incomplete status, work, elapsed time and materialization bytes, but does not change A–E or the First Breath arm ordering. If the existing tokenization cannot be supplied without a new analyzer, mark this lane unsupported instead of inventing one.
8. Integrate Chrysalis into Memory Ascent behind a distinct lexical-provider seam and exercise it in shadow mode. Keep GENESIS NativeIndex as the default and preserve its candidate ordering until matched parity and resource evidence qualify a change. Never treat an FST key as a canonical entity.
9. A First Breath-only numerical arm establishes only the numerical organ on LongMemEval. Claiming the complete Memory Ascent consumer requires a separate end-to-end arm that invokes the actual GENESIS lexical + First Breath numerical + structural consumer over the same pinned source revisions.

## Receiver decisions still required

- Confirm the maximum sessions and exact vector norm for each frozen LongMemEval case in a metadata-only preflight.
- Select whether the First Breath comparison is compact approximate or exact-backed refined; report both separately if both are run.
- Decide whether the next receiver must qualify only the First Breath numerical organ on LongMemEval, or the full three-organ Memory Ascent consumer as a separate arm.
- Pin the adapter that maps ORRÆA session identities and source bytes into the Memory Ascent store without changing the original workload.

The full source/limit crosswalk is in `C:\code land\clean-rust\experiments\native-observatory-integration-limits-v01\CROSS-SYSTEM-LIMITS-AUDIT-V01.md`.

## Implementation follow-up

`EvidenceConsumer::answer_with_chrysalis` now exposes the optional exact candidate lane over a pinned `Universe`. Verified controls compare ordinary answers and check denied, stale and wrong-generation candidates. The ORRÆA release arena has an opt-in First Breath arm with exact-backed 4-bit activation and depth-limited refinement. The arm reuses the original document vectors, validates source spans, releases each case activation and records one additional query embedding per successful case.

Local usage, measured binary identities and verification receipts are kept in `C:\code land\clean-rust\experiments\native-observatory-integration-limits-v01`.



