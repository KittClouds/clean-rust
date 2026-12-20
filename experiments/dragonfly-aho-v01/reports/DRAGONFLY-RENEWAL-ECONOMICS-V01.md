# DRAGONFLY-RENEWAL-ECONOMICS-V01

Status: DA-05 report. AI-only engineering review; no human review. Ratios and comparisons are within this host and this run only.

Source: `benchmarks/DA05-RECOGNITION-REUSE-V01.json`, produced by `chrysalis-harness/src/bin/recognition_reuse.rs` (release, Windows 11, AMD Ryzen 7 5800X3D, rustc 1.96.0). Contract: `contracts/DRAGONFLY-RECOGNITION-REVISION-CONTRACT-V01.md`. Receipts: `receipts/DRAGONFLY-RECOGNITION-REUSE-RECEIPTS-V01.json`.

## 1. Question

Directive section 47 asks for the complete recognition lifecycle cost, and it forbids claiming an improvement when work has only moved to an unmeasured stage. Section 45 asks that unnecessary compilation be avoided, and that required renewal is never skipped. This report measures both, at 25,000, 100,000 and 200,000 live surfaces.

## 2. Measurements

Each scale is loaded, published once, and then exercised by four cases. The population is scale minus one, plus one reserved slot for the cancellation, so the peak live count is exactly the consumer limit. Times are medians where a median is stated; otherwise they are single measurements.

| Measure | 25,000 | 100,000 | 200,000 |
| --- | ---: | ---: | ---: |
| Bulk load, incremental, 4,096 per batch (ms) | 562 | 5,068 | 17,795 |
| Full generation build, median of 3 (ms) | 66.4 | 420.8 | 864.0 |
| Unchanged: snapshot plus fingerprint decision, median of 5 (ms) | 0.0001 | 0.0001 | 0.0001 |
| Unchanged: retained bytes of the reused generation | 0 | 0 | 0 |
| Metadata-only: upsert (ms) | 56.4 | 300.6 | 639.6 |
| Metadata-only: reuse build (ms) | 0.0007 | 0.0009 | 0.0010 |
| Metadata-only: publication, redundant (ms) | 0.0009 | 0.0014 | 0.0013 |
| Cancellation: add and remove, two mutations (ms) | 103.6 | 559.5 | 883.5 |
| Cancellation: reuse build (ms) | 0.0005 | 0.0008 | 0.0008 |
| Cancellation: publication, redundant (ms) | 0.0005 | 0.0005 | 0.0005 |
| Renewal: upsert (ms) | 48.1 | 283.8 | 517.7 |
| Renewal: build, fingerprint differs (ms) | 59.5 | 411.1 | 866.1 |
| Renewal: publication, validated (ms) | 10.1 | 50.9 | 107.2 |
| Renewal: retained bytes of the new generation | 18.6 M | 73.4 M | 146.9 M |
| Renewal: bytes of two generations coexisting during publication | 37.2 M | 146.9 M | 293.8 M |
| Explicit coherence check, full derivation (ms) | 48.7 | 302.5 | 529.8 |
| Scan, 816 KB haystack, median of 7: before and after renewal (ms) | 17.0 / 18.5 | 24.8 / 24.2 | 50.4 / 29.7 |
| Matches before and after renewal | 50,000 / 49,997 | 50,000 / 49,999 | 50,000 / 49,999 |

Two checks in the run:

- Reuse equals a fresh compile. At every scale, the reused automaton of the metadata-only candidate produced the same scan output as a fresh compile of the same snapshot (`reuse_equals_fresh_compile_on_scan` is true at all three scales). The harness asserts this; it is not only reported.
- The match count drops by exactly the number of occurrences of the renamed entry in the haystack: three at 25,000 (its index recurs three times in the fixed sequence) and one at 100,000 and 200,000. The renewed surface is found and the old one is not.

## 3. Lifecycle cost at 200,000 (directive section 47)

The directive's formula is: total = initial construction + scanning + change detection + renewal + publication + retained-generation overhead.

| Component | Cost at 200,000 | Notes |
| --- | --- | --- |
| Initial construction | bulk load 17.8 s; first build 0.86 s; first publication about 0.1 s | Bulk load is incremental DA-04 behaviour (R-DA04-02). The first publication validates the full candidate. |
| Scanning | 30 to 50 ms per 816 KB haystack | Medians of seven scans. Scan timings vary by about 30 percent across runs on this host (see section 5). Renewal did not measurably change them. |
| Change detection, no change | 0.0001 ms | Snapshot acquisition and the fingerprint comparison. |
| Change detection, a mutation | Not isolated | The ledger's per-mutation work is a few 128-bit hashes over the touched surfaces. Mutation time is dominated by the catalog copy that DA-04 already had (R-DA04-01): upsert 518 ms here, 488 ms in DA-04. |
| Renewal, recognition-relevant | upsert 0.52 s + build 0.87 s + publication 0.11 s = 1.50 s | Capture, compile and publish, without the upsert: 0.98 s. |
| Publication, no change | 0.0013 ms | A shared candidate is compared, not revalidated (ABI section 5). |
| Avoided compilation | 0.87 s of build per avoided publication | Every redundant, cancelled or metadata-only publication. |
| Retained generation memory | 147 MB per generation (735 bytes per surface) | Not split between automaton and inventory (R-DA04-04). |
| Temporary coexistence | 294 MB during a renewal publication | Two generations until the old reader drops its handle. |

Net effect. Where a publication is redundant, the saving is one full build (0.87 s at 200,000) and no new generation memory. Where a change is recognition-relevant, the cost is the same as DA-04's compile-and-publish path, plus the mutation. The ledger does not add a measured cost to either path.

Break-even. Avoided compilation pays whenever the fraction of publications that are redundant is large. A workload in which every publication renews recognition gains nothing from the ledger, and it pays the same 1.5 s per renewal as before.

## 4. Reuse controls (directive section 45)

Compilation is avoided for every case the directive lists:

- redundant insertion, and removal of an absent key: no fingerprint change, no compile (test `redundant_insertion_and_absent_removal_compile_nothing`);
- metadata-only updates: no fingerprint change; the automaton is shared; the scan equals a fresh compile (test `a_metadata_only_change_reuses_the_generation_without_compilation`; benchmark);
- physical FST reconstruction and arena reclamation: the store reports a rebuild and the fingerprint is unchanged (test `physical_reconstruction_and_arena_reclamation_do_not_renew_recognition`);
- repeated activation of an identical inventory: the publication is redundant (test `returning_to_the_published_effective_inventory_is_recognised`).

Renewal cannot be skipped for the cases the directive lists:

- new admitted pattern and removed admitted pattern (tests `a_new_admitted_pattern_requires_renewal`, `a_removed_admitted_pattern_requires_renewal`);
- changed recognition identifier mapping (test `a_changed_surface_identifier_requires_renewal`);
- changed normalization profile or kernel limit (test `a_different_kernel_envelope_or_normalization_profile_refuses_reuse`);
- changed eligibility affecting recognition: the bundle is renewed and published, while the automaton is correctly reused because scope is not encoded in it (test `an_eligibility_change_renews_the_bundle_and_reuses_the_automaton`);
- changed matching semantics: these are constants of the profile and the kernel version, and a change to either is in the inventory digest, so it renews by construction.

Reuse was demonstrated by compilation avoidance and by correct output. The directive says a revision counter changing less often is not evidence. The renewal decisions here use the fingerprint and both digests. Each consecutive state pair in the random sequence test is checked both ways: equal fingerprints mean equal digests, and equal digests mean equal fingerprints (`the_fingerprint_agrees_exactly_with_the_digests_on_random_sequences`).

## 5. Findings from measurement

1. The first full benchmark run found a regression I had introduced. The fingerprint's explicit coherence derivation ran on every build, and the member ledger was keyed by owned strings, so every catalog copy copied them. The build went from 0.74 s to 1.39 s, and the renewal upsert roughly doubled. Both were fixed (the derivation moved to `check_coherence`, and the ledger now uses 128-bit keys), and the fixed run is the one reported here. The superseded run is kept as `benchmarks/DA05-RECOGNITION-REUSE-ATTEMPT-02-SUPERSEDED.json`.
2. The first DA-05 attempt failed at 200,000 with `KeyLimit { keys: 200001, max: 200000 }`. The harness added a surface to a full population, and the store refused it, which is the intended guard. The harness now reserves one slot. The failed attempt is kept as `benchmarks/DA05-RECOGNITION-REUSE-ATTEMPT-01-FAILED.stderr.txt`.
3. Against DA-04, the same measured phases are within host noise: full build 864 ms against 744 ms (672 ms in DA-04's earlier run), renewal upsert 518 ms against 488 ms, validation 107 ms against 103 ms, bulk load 17.8 s against 18.7 s. The bulk load at 100,000 is 5.1 s here and 4.2 s in DA-04, which shows the host's spread. I attribute the differences to that spread, not to the ledger, because the build and validation code paths did not change. The ledger's own cost per mutation is not isolated (section 3).
4. Scan timings vary by about 30 percent between runs on this host (the 200,000 "before" figure was 46.9 ms in one run and 50.4 ms in the final run). The result is that renewal does not measurably change scan speed. It is not a claim that scanning got faster.

## 6. Limits of this measurement

- Synthetic and Alex-shaped: one surface per entry, three-token labels, no aliases. Real dictionaries with aliases can share surfaces and buckets; the exactness test covers that case, but the timings do not.
- Single host, single run per phase except where a median is stated. Ratios are within the run only.
- T-MEM (retained memory against Daachorse 0.4.1) is not assessed here. It is deferred to DA-06.
- The 60-second concurrency run is recorded separately in the receipts, with its own result.

## 7. Gate status for DA-05

| Gate | Bound | Measured | Outcome |
| --- | --- | --- | --- |
| T-REUSE recompilation | 0 recompilations for no-change batches | Unchanged and metadata-only cases: zero builds of the automaton (asserted in the harness and in tests) | Pass |
| T-REUSE digest | digest at most 5 percent of build, after redundant and cancelled mutations | Redundant publication 0.0013 ms, 0.0002 percent of the 866 ms build. The fast path computes no digest. | Pass for the redundant and cancelled path |
| T-BUILD | construction at most 2.0 s at 200,000 | 864 ms median | Pass |
| T-LIFE | capture, compile, publish at 200,000 at most 2.0 s | 0.0001 + 866 + 107 ms = 0.97 s for a renewal | Pass |
| T-CONC | 8 readers, 1 publisher, 60 s | See the receipts | Recorded in the receipts |

The renewal digests (about 41 ms of 866 ms at 200,000) remain the work of a new recognition object. That is the cost of independent verification, and it is not on any redundant path.
