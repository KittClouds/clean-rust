# GENESIS Camp IV · IG-01M Preflight

Attempt: `genesis-camp-iv-ig01m-20261204-a001`  
Status: M0 evidence recovery underway; M-Q and all developmental work held  
Authority: Owner GO, measurement-only, proposed evidence, metadata-only

## Authorization and preservation

The two governing attachments are pinned by SHA-256 in `IG01M-REFERENCE-AND-EXECUTION-MANIFEST-V01.json`. The Owner GO authorizes isolated diagnostic instrumentation, synthetic measurement qualification, the bounded information census, 36 LONGPROSE P2 queries, offline replay, applicable existing goldens, and scientific closeout. It expressly withholds successor treatments, clean timing, production integration, frozen-parent edits, and all scope expansions.

No prior diagnostic, executable, observation, or registered attempt has been edited or rerun. The previous IG-01R / IG-02A closeout remains `IV-G0 PASS_BOUNDED`, `IV-G1 OPEN_UNRESOLVED`, and `IV-G2 OPEN_UNRESOLVED` at its stated limits. P2-R and P2-M remain unimplemented; no trigger is inferred from aggregate counts.

## M0 evidence recovered

The prior local and Library records identify 101 LONGPROSE documents, the frozen 36-query set, and the 100,000-document SCALE seed-102 generator. The current 40 source files of `gen-engine-scale-w1` match the exact hashes in the prior diagnostic manifest. The prior P2 summary records 36 complete rows and aggregate totals of 3,923 spans, 21,288 occurrences, 59,560 encoded bytes, and 314,562 header visits. That is not an ordered key trace and does not establish E0-E5 completeness.

The recovered posting atlas is aggregate-only (SCALE: 5,894,854 records and 45,145,496 lexical bytes, with populations not yet reconciled). The exact-impact artifact explicitly says the stored `f32` census was not observed. The occurrence atlas gives totals but not ordered logical records. The stream atlas gives total bytes, document offsets, and header visits, but not stream lengths, key order, decoder state, or restart requirements. The previous replay artifact says replay was unavailable because geometry, state widths, and access keys were missing.

Source inspection found that P2 stores document and namespace offsets plus delta-coded stream bytes. Its current aggregate counter increments once per walked term header. The enumeration path materializes an intermediate descriptor vector. Its `span_count` path suppresses decoding errors while `for_each_span` propagates them. The historical counting allocator counts allocation requests but does not maintain live bytes through deallocation, so it cannot by itself satisfy the new allocator-live contract.

The old result projection and all prior registered artifact hashes remain intact. No source text or parsed corpus payload has been copied into Library.

## Why execution is held

The GO sets an 8 GiB hard ceiling for new temporary disk, a 1 GiB diagnostic-output sublimit, a 4 GiB Job Object commit limit, and 5,400 cumulative supervised seconds. The inherited runner does enforce the memory limit and elapsed ledger, but its disk guard samples directories once per second and stops at 6 GiB. Its own receipt expressly says this is not a filesystem quota or absolute peak measurement. `fsutil quota query C:` returned access denied; no active volume quota was observable. A one-second sampler is not being relabeled as hard enforcement.

Before any compile, test, control fixture, workload construction, golden suite, or replay, this attempt must mount two empty, size-capped scratch volumes: 6 GiB on `G:` for build and temporary files, and 0.75 GiB on `H:` for all diagnostic outputs. Their combined virtual capacity is 6.75 GiB; the smaller output volume is itself below the 1 GiB sublimit. The two VHDX files are bounded by those capacities, with margin below the 8 GiB limit. A Windows consent prompt is required because the current shell has a filtered, non-elevated token. The setup script is prepared; no volume has been created or mounted yet.

If either drive letter is occupied, the filesystems are not NTFS, the setup script cannot verify the virtual capacities, or the bounded volumes cannot be established, stop the dependent work and preserve this attempt as blocked. Do not fall back to the sampled disk stop.

## Gate state

- M0: prior records and current source identity recovered; measurement-gap inventory written.
- M-Q: not run and not qualified. No synthetic control is marked as passed.
- Developmental constructions and 36-query workload: not started.
- Golden suites: not started.
- M1–M5: not started.
- Treatments and production changes: not authorized and not performed.

