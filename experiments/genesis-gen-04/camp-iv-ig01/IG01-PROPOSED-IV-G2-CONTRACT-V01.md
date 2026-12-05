# Proposed IV-G2 Contract V01 — P2 Access Resurrection

Status: proposed research handoff only; not execution authorization.

## Question

Does adding deterministic restart navigation to the existing P2 document-stream representation recover selective positional access without violating exact logical and retrieval behavior, and which access mechanism explains its historical LONGPROSE slowdown?

## Frozen reference and treatment

- Preserve IDX-P2 and the applicable R0/P1 references byte-for-byte.
- A successor with restart checkpoints must have a new source/build identity and profile; no mutation of frozen parent artifacts.
- Freeze corpus, query order, feature/profile, budgets, source hashes, executable hashes and acceptance thresholds before any workload run.
- First validate the output path using a non-workload temporary write and verify the final result directory before execution.

## Required direct counters

Per query and aggregate: stream headers visited, directory probes, span descriptors produced, positional occurrences visited/decoded, encoded bytes read, decoded bytes written, repeated `(namespace,doc,term)` lookup count, `for_each_span` temporary capacity/allocations, query scratch peak, result/refusal status, and stage timings. Label counters by instrumentation point.

## Exactness checks

Compare ordered logical span records and multiplicity; `field`, `pos`, `seg`; exact posting `doc` and `impact.to_bits()`; acquisitions; candidate IDs/score bits; menu order/ties; delivered IDs; typed refusal and completion. Include mutation controls for source mapping and unsupported configs. An output hash supplements record-by-record comparison.

## Execution envelope

Use only the previously authorized historical LONGPROSE and SCALE 100K developmental inputs if a future contract permits them. One run per arm; no outcome-based query selection. Define process-tree private commit, temporary disk growth and wall-time monitoring before the run. Historical LONGPROSE work must directly measure LONGPROSE; mixed counters cannot stand in for it.

## Decision outcomes

- `ACCESS_MECHANISM_SUPPORTED`: direct counters show a specific navigation/decode/repeated-lookup cost and restart treatment reduces that work while preserving exactness.
- `NO_MATERIAL_NAVIGATION_CAUSE`: direct traces falsify the header-navigation hypothesis; investigate another measured mechanism, not a new codec.
- `INVALID_OR_UNRESOLVED`: parity or instrument fails; preserve the attempt and do not claim rescue.

Latency from a single developmental pass remains diagnostic, not a qualified performance improvement. No virtual geometry, different codec, score change, production use, or IV-G3+ activity is included.
