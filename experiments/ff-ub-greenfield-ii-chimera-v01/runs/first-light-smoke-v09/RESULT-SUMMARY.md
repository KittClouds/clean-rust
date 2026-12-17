# First Light v09 · Ambiguous identity diagnostic

**Run:** `chimera-first-light-ambiguous-v09`  
**Date:** 2026-12-13  
**Status:** `SMOKE_COMPLETE` · **Qualification:** HOLD · **Device:** CPU

The synthetic query surface `Acme` matched two distinct organization nodes in one graph. The original union-start run was retained. Two additional G-reasoner calls each conditioned the start mask on exactly one candidate and emitted a raw score vector plus stable ranking over all five graph nodes.

The receipt keeps both canonical IDs, reports `AMBIGUOUS_NO_AUTOMATIC_RESOLUTION`, sets `resolution` to `NONE`, and leaves `selected_entity` null. The candidate-conditioned rankings differ, but these raw scores are uncalibrated and do not establish which Acme occurrence the question intended. No identity-resolution behavior was added.

An independent structural audit reconstructed both candidate rankings and the union ranking from their raw vectors and passed 18 checks. The request is bound by SHA-256 `729efb4ef583011ada0af376fbc33bbef5f7874ad238ad0c253197ec0b7e6b45`; the graph snapshot is bound by SHA-256 `f277a3b7f8f45f4057a25474a3290021abae14087112e1ae901132223a9a06a9`. The adapter's existing direct-reference check remains exact.

Measured once on CPU: 27.36 seconds wall time, 3.49 GB peak working set, and 46.37 ms for both candidate-conditioned forwards. Available host memory was 10.54 GB at process start and 7.74 GB at end. These are one-run smoke measurements, not a throughput or deployment estimate.

Artifacts: `result.json`, `IDENTITY-AUDIT.json`, `TEST-RESULTS.json`, `RESOURCE-LEDGER.jsonl`, `ATTEMPT-01-START.json`, `ATTEMPT-01-RESULT.json`, and `EXECUTION-IDENTITY.json`.

**Nonclaims:** no truth labels, no correctness/accuracy estimate, no entity resolution, no generalization claim, no fitting or parameter update, and no CUDA use.
