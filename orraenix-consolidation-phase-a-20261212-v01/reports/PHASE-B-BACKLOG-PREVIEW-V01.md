# Phase B backlog preview V01

This is a measurement-derived backlog only. Phase B has not started because Phase A exit gates are open and the approved execution envelope is exhausted.

| Priority | Cost signal | Candidate treatment | Required acceptance before retention |
|---|---|---|---|
| 1 | Idle embedder release is guarded by serving-engine presence; idle ≤150 MiB was not measured. | Add explicit active-query/refresh leases and evict only after all pins release; coalesce wakeups. | Race slow queries, refresh, revocation and simultaneous wakeups; verify memory returned and exact reopen/query behavior. |
| 2 | Warm private memory is about 1.2 GiB against 750 MiB. | Attribute model, snapshot, vectors, graph, lexical state and caches; then share immutable/mapped state or remove measured duplicate materializations. | Separate model-only floor, private memory, mapped residency and page faults; exact query parity and fresh-process/idle checks. |
| 3 | A one-span update writes about 616 MB and takes about 40 seconds against 10 MB/3 seconds. | Prototype immutable segment reuse with atomic generation manifests and affected-dependency closure; retain full-build fallback. | Compare same source population against clean reference; verify global IDF/graph effects, reader pinning, recovery and rollback. |
| 4 | Equivalent graph states serialize in different orders. | Canonicalize hash-map traversal at persistence boundaries if byte reproducibility has operational value. | Prove unchanged logical graph and query outputs; measure serialization and runtime cost. No mathematical changes. |

Do not combine treatments. Reopen only after the approved aggregate budget is reset and the exact deployed source/lock binding is resolved or explicitly amended.
