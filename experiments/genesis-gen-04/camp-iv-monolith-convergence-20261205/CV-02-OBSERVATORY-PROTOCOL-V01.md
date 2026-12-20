# CV-02 Compression Cost Observatory Protocol V01

Status: frozen before running the new diagnostic harness; developmental measurement.

## Purpose and controls

Measure the actual current in-memory CV0-CV3 posting streams on the two already-authorized populations. The diagnostic build is isolated by `cv_cost_observatory`; that feature is absent from all clean timing executables. The four profile builds otherwise use the exact arm feature sets frozen in `CV-04A-CLEAN-TIMING-PROTOCOL-V01.md`, DirectDenseScratch's common V3-A/B engine construction, and the common exact-capacity treatment. No source corpus, query, contender, scoring rule, or positional representation is changed.

For each workload/arm, construct once and compact capacities, derive list and local-palette-width strata in an untimed census, then record six full-stream samples for each of four layers in the following fixed order:

1. Identifier traversal only: raw `DensePosting.doc` in CV0/CV1 and the native `DocumentIdCursor` in CV2/CV3. CT1's documented raw fallback channels remain raw.
2. Impact traversal only: raw exact impact bits in CV0/CV2 and the native term decoder in CV1/CV3. A1-P term-decoder initialization occurs once per list, as in native scoring.
3. Paired document/impact traversal in canonical channel, term, posting order.
4. Paired reconstruction plus the unchanged non-additive max-pool consumer operation (`impact * q`, then replace the document/group score only when the candidate is greater). A deterministic coefficient is assigned per term to keep multiplication observable. This is a one-group consumer-kernel diagnostic, not a full query or evidence of semantic equivalence beyond the exact checksum controls.

Each measured output is guarded by a rolling checksum retained in the receipt. The Level 4 score state is passed through `black_box` before the timer stops and receives a separate output checksum. No reconstructed population is retained after a pass. Level 4 reports its exact scores/stamps/touched workspace capacity. Decoder initialization and checked cursor/decoder operations are included. The first sample is activation-inclusive; later samples repeatedly traverse the same complete posting population. None is described as cold-storage execution.

## Access regimes

In addition to per-channel list counts and total postings, measure Level 3 over these deterministic subsets: nonempty lists of at most 32 postings; at least 256; at most 1% density; at least 25% density; local A1-P code widths 4 and 5; a fixed set of up to 128 nonempty medium lists (33-255 postings, falling back to the first nonempty lists); and six disjoint list-ordinal buckets traversed in bucket order to expose a rotating working set. Thresholds are diagnostic bins, not claims of universal cache boundaries. Report selected list/posting counts for every sample. The rotating result is not paired across samples because each sample intentionally selects a different bucket; compare identical bucket index across arms.

All workload passes use the real distribution of the authorized corpus. The local-width strata are calculated from exact decoded IEEE-754 patterns; they are not inferred from aggregate histograms. External IDs in these two fixed workloads are the original contiguous passage IDs, so the CT1 internal document ordinals used by the candidate's actual query cursor remain the measured identities.

## Reporting limits

Report per-sample elapsed nanoseconds, operations, checksums, median/range, and ns/operation; do not treat the six repetitions as independent data or infer hardware counters. The diagnostic loop's checksum work is included equally in corresponding arms and is a measurement instrument. Hardware cycle, instruction, cache, TLB, and traffic counters are unavailable unless the host provides a supported read-only facility; do not fabricate them. This observatory does not establish end-to-end latency. The separately frozen 48-invocation native timing protocol remains the only clean latency comparison.

The diagnostic is measurement-only. It does not authorize CV0-S, CV4, microbatch, width-specialized, parallel, or Slipstream treatments. Any optimization selected from these results requires its own append-only source identity, exactness requalification and, where timing is used for confirmation, a separately frozen confirmation plan.
