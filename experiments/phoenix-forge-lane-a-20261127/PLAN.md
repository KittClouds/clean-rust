# Phoenix Forge · Enoch-only optimization ledger

## Scope and guardrails

- Corpus: only `THE COMPLETE Enoch.txt`, 329,220 bytes, SHA-256 `1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df`.
- Parsed source, source text, model outputs containing spans/surfaces, and temporary indexes remain transient and are dropped after each run. Receipts may contain aggregate counts, timings, digests, and build identities only.
- Preserve every original pass, failure, null result, timeout, and superseded receipt. New runs get new receipt filenames; never overwrite.
- Do not open or index the Bible, story/manuscript collections, or other natural corpora.
- No production promotion or edits to canonical Phoenix crates. Implementation belongs in this experiment or an explicitly isolated local dependency fork.

## Imported optimization loop

The linked inference-optimization skill targets LLM serving, so its token/sec ceilings and stack-specific knobs do not directly apply to GLiNER NER. Reuse the method: establish a measured baseline, profile the dominant stage, test one change at a time, bracket candidates with controls, retain failures, enforce output and resource gates, and qualify a clean pinned build before any later promotion.

For this runner, a passing performance candidate must use the same source revision, model assets, labels, threshold, precision, segmentation/window boundaries, coverage, and output-coordinate checks as its control. Report exact mention identity separately from score differences. Do not call request batching or concurrency a win unless end-to-end latency improves and all source coverage remains intact.

## Existing baseline and first target

- B02: whole-source CPU FP32 GLiNER, 237 windows, 71,340 model words, 4,420 mentions, exact repeated fingerprint; measured median 107.306 s. It is a single-source exploratory latency/coordinate baseline, not semantic-quality evidence.
- B08 r3: integrated CPU generation, 4,427 mentions, 26 chapter/preamble regions, 236 windows; three-run median 101.415 s. In the first measured trial, NER used 101.399 s while parse, structure, and QPS together used about 16 ms.
- Machine identity was not bound to all early B02/B08 receipts. The directly observed host in the 2026-11-28 pool and CPU-cache runs is an AMD Ryzen 7 5800X3D (8 physical / 16 logical processors), 34,239,672,320 bytes RAM, Windows 11 Pro build 26300, Balanced power scheme. Do not retroactively assign that identity to older receipts. Those two current runs used CPU only.
- Strict CUDA provider execution has since been demonstrated in isolated ORT 1.30 trials, but is not qualified: the matched CPU and CUDA arms were faster on CUDA while returning different mention identities, and both differed from frozen B08. Keep those failures and the CPU reference; do not call the CUDA timing a usable speed win.
- One earlier note named an RTX 3080 and CUDA 12.8/cuDNN. Treat that as an unbound historical inventory until a receipt directly records the device and runtime for a new GPU trial.

## Flight queue

### F01 · GPU execution

**Status: placement demonstrated; output qualification failed.** Strict CUDA registration and device execution were observed. In the five-pair ORT 1.30 comparison, CUDA median was 7.329 s versus 87.465 s on the CPU arm (11.93× on this single measured setup), but CPU and CUDA each produced 4,423 mentions with two identity mismatches in each direction; the result was not exact to frozen B08's 4,427. Matched scores differed by at most 0.00250, with zero observed threshold crossings. This is a diagnostic speed ratio, not an accepted win.

Next GPU work must isolate why mention identities differ before another broad timing run. Preserve the CPU reference and all failed receipts. A device flag or fast timing is insufficient for promotion.

### F02 · Window batching

**Status: scout parity failed.** The strict CUDA batch-size scout tested 1, 2, 4, and 8 once each. Batch size 1 returned 4,423 identities; size 2 returned 4,424, size 4 returned 4,423 with a different identity set, and size 8 returned 4,422. Matched-score maximum drift was 0.00171, but there were missing/extra identities and no repeated paired timing. Do not rank or promote these batch sizes. First diagnose the output mismatch under fixed shapes, masks, and window boundaries, recording only aggregate counts and hashes.

### F03 · NER payload reuse

**Status: CPU cache correctness, unchanged-refresh performance, and repeated insertion/deletion performance passed; full-pipeline performance remains open.** The CPU R1 run matched frozen B08 exactly at 4,427 mentions / 236 windows / fingerprint `e243fc22…91e1e`. An unchanged refresh hit all 26 regions, avoided 236 windows, and read back exactly. One-region insertion and deletion each missed only the changed region (2 and 3 windows executed respectively), correctly rebound downstream source coordinates, and matched a clean full rebuild. Changing the threshold invalidated all 26 regions and also matched a clean rebuild. The in-process cache was dropped before receipt write; no parsed source, mention payload, or synthetic revision was persisted.

Single-run timings: initial full inference 112.428 s; unchanged refresh 0.752 ms; insertion 0.762 s versus 105.952 s clean rebuild; deletion 1.429 s versus 103.449 s clean rebuild; dependency invalidation 101.344 s versus 103.847 s clean rebuild. Repeated paired testing now qualifies insertion and deletion on this same preloaded CPU session: three alternating pairs per edit, exact candidate-to-clean output parity in all six pairs, 2/236 windows executed for insertion and 3/236 for deletion. Median insertion was 0.812 s versus 103.319 s clean (127.26×); median deletion was 1.273 s versus 99.816 s clean (78.38×); all six incremental arms won. This does not qualify full parse-to-generation latency or durable cache lifecycle. The earlier CUDA cache R1 remains a separate within-runtime pass that did not match frozen B08; it is not replaced or erased by this CPU result.

CPU R1 engine receipt: `receipts/forge-enoch-f03-cpu-transient-cache-r1.json` (SHA-256 `8b2b8331b66d116129d26e0baeaea91f9723b69ca4224fdd65ac01699d3f14f7`). Monitor: `receipts/forge-enoch-f03-cpu-cache-monitor-r1.json` (SHA-256 `887ddd3a5bbe3d0e243b9a218e16c48812557088df10db0f16bd8b172bdc04e3`); 545.6 s wall time, 1,209 MiB peak working set, 9,751,900,160-byte minimum free memory.

A six-pair alternating cache-hit versus clean-inference run then passed on the same preloaded CPU session. All six cache refreshes hit 26/26 regions, avoided 236/236 windows, and beat their paired clean inference; every cache and clean output matched each other and frozen B08. From the six raw timings, the conventional even-sample medians are 0.7435 ms cached versus 100.6904 s clean (135,427.5× ratio); the 3% threshold and all-pairs gate passed. The run took 716.3 s wall time, peaked at 1,206 MiB working set, and retained at least 9,933 MiB free memory. The original benchmark receipt uses the upper middle order statistic for six samples; its metadata-only erratum supplies the conventional averaged-middle median without changing the decision.

Benchmark receipt: `receipts/forge-enoch-f03-cpu-cache-hit-benchmark-r1.json` (SHA-256 `5534014e0e40fadb99b147a5a56d94f0c994f28c2b65a30f5aff95c47b6ef6e2`). Resource receipt: `receipts/forge-enoch-f03-cpu-cache-hit-monitor-r1.json` (SHA-256 `6d99619533b529eac08a9fb335416771d7bd507e07a1ff947d5d1dac46e1dccf`). Median correction: `receipts/forge-enoch-f03-cpu-cache-hit-benchmark-r1-erratum.json` (SHA-256 `e4f9989b4888ac39743e81fda9f936060652a4245d20b8d5c856d47b0639924c`).

Repeated edit benchmark: `receipts/forge-enoch-f03-cpu-cache-edit-benchmark-r1.json` (SHA-256 `6bf1f58b833690e87c9f02e9ace9177e38aa0feb7d11a52e3db8374d4a7e8d5d`). Monitor: `receipts/forge-enoch-f03-cpu-cache-edit-monitor-r1.json` (SHA-256 `60d9263b4697c92473ea988102b98bec5b711a7b079b83a24f8bcf88bfda17b2`); 719.7 s wall, 1,205 MiB peak working set, at least 8.39 GiB free physical memory. The initial wrong-reference preflight attempt is retained at `receipts/forge-enoch-f03-cpu-cache-edit-preflight-r1-failure.json` (SHA-256 `218f22b62db7ee33a8ac01139ffe6066bef788ae4538f83cf2311f58c29bc84d`); it failed before launching inference and was corrected to the pinned B08 receipt.

### F04–F06 · Integration and convergence

**Status: integrated evidence foundation passed; semantic convergence is not qualified.** R4 joined ALEX exact-surface evidence and CPU GLiNER candidates through source byte coordinates, produced Dynamic Chunking frames, and compiled a transient invariant-checked evidence graph. Five graph trials were exactly repeatable: 5,656 atoms, 7,948 bundles, 37,947 evidence anchors, 3,126 weak same-surface projections, zero invariant failures. The run reproduced frozen B08 NER exactly and stored no parsed document, lexicon, frames, graph, or mention surfaces. It emitted zero semantic facts, zero roles, and zero semantic relationships by design. These counts establish integration mechanics only, not entity resolution, fact extraction, or semantic quality.

R4 receipt: `receipts/forge-enoch-integration-f04-f06-r4.json` (SHA-256 `6f2246ee97406ff0a58ed465f6307d56890f6081c0386e66f1f9592685ac263c`). R1–R3 failed attempts remain preserved.

### Pool-shape control/candidate result

Three interleaved pairs compared 2 workers × 4 ORT threads against 4 × 2 on the observed 8-core / 16-logical host. The candidate lost all three pairs on both NER and end-to-end time: medians 121.158 s / 129.323 s versus 97.048 s / 102.609 s. Its speed ratios were 0.801 / 0.793, with the same total of eight ORT threads. Keep 2 × 4. Receipt: `receipts/forge-enoch-pool-shape-cbr-r1-result.json` (SHA-256 `126740f14b406d359eb1c354b3f08611cc5484d3ee32bda4debed10585c8cda1`).

### Next measured work

#### Skill-transfer update · 2026-11-28

The external inference-optimization skill is LLM-serving-specific; its useful
transfer is the experimental loop, not token/KV/speculative-decoding knobs.
For this finite NER runner, use frozen-input controls, interleaved candidate
pairs, exact output gates, stage/resource telemetry, and immutable attempts.
The full mapping is recorded in `INFERENCE_OPTIMISATION_SKILL_ADAPTATION.md`.

F01's metadata-only mismatch diagnosis completed in R5 after preserving the
R1/R2 busy-device deferrals and the R3/R4 controller failures. R4 isolated the
CUDA startup failure to a child-process DLL search path missing staged CUDA 13
and cuDNN 9 libraries. R5 fixed only that child environment and pinned all 20
runtime DLLs before and after inference. CPU/CUDA both returned 4,423 mentions;
4,421 identities matched, two identities were unique to each provider, and
one shared-coordinate label set differed. Both diverged from frozen B08 at
4,427 mentions. Thus CUDA inference is operational, but output correctness is
not qualified and its timing is not accepted as a speed win. Per-operator
placement and semantic quality remain unproven. See the R5 receipts and
`NEXT_RESEARCH_PASS.md` for the closed diagnostic and the next gated research.

1. Investigate adaptive inference with cheap deterministic decisions; compare every skipped or reused neural region against full GLiNER on the same Enoch revision and retain exact parity/recall gates.
2. Extend dependency-aware transient caching from NER payloads through meaning frames and graph reconstruction; require clean full-rebuild equivalence after chapter edits, deletions, offset shifts, and dependency changes.
3. Revisit heterogeneous CPU/GPU selection only after provider and batch outputs meet an explicitly qualified correctness contract. Measure complete operations, not isolated kernels, and keep the frozen CPU reference.
4. Explore a future KESTREL shared-context interface as a separate design study; do not share or ingest KESTREL data in this Enoch-only flight.
5. Keep F04–F06 on Complete Enoch only. Any semantic-quality claim needs a declared truth/evaluation protocol. Do not escalate to the Bible or story corpus.

## Receipt discipline

Every attempt records a new metadata-only JSON receipt with source/model/runtime/runner identities, exact protocol and configuration, correctness gates, resource measurements, timing samples, and a bounded claim. A failed attempt still gets a failure receipt. Raw Enoch content and parsed products must not appear in logs, receipts, profiles, or caches.
