# GE-05 Engineering Proposal v01

## Status

Proposal only. GE-05 is not commissioned or executed by GE-03I. No lifecycle architecture, production integration, or new retrieval behavior is authorized by this document.

## Objective

Measure the resource and lifecycle costs of the existing GENESIS computational spine as a complete, pinned request, then identify whether any future engineering change is justified by observed bottlenecks. The proposal inherits the synthetic-only boundary until a separate owner disposition selects an authorized population.

## Proposed stages

### GE-05A — Measurement contract and pinned baseline

- Freeze executable, source, lockfile, request, fixture, index, `.pnss`, `.pgg2`, sidecar, and provider identities.
- Define private commit, working set, mapped residency, allocator, bytes-read, disk-growth, and elapsed-time measurement sources and their limits.
- Run the current Inspector unchanged, with separate cold-open, warm-open, query, correspondence, traversal, reverse-resolution, and receipt stages.
- Reconcile process, OS, and instrument counters; mark unavailable measurements rather than estimating them.

### GE-05B — Provider construction and reopening

- Compare transient CSR construction plus traversal with parent-bound mmap sidecar open/reopen plus traversal.
- Separate construction cost, validation/hash reads, mapped virtual size, page residency, query work, and retained state.
- Use the same pinned topology, authority-availability state, requests, and ordered output digests.

### GE-05C — Bounded concurrency and reusable state

- Only after a separate concurrency grant, exercise bounded parallel readers and independent workspaces.
- Measure aggregate commit and residency, queueing, cancellation, request isolation, and tail latency.
- No adaptive frontier policy or learned behavior is included.

### GE-05D — Interruption and publication lifecycle

- Only after an explicit lifecycle scope is commissioned, test interruption during input verification, provider open, traversal, and receipt publication.
- Specify atomic output behavior, partial-result handling, stale-input detection, restart behavior, and generation pinning.
- This stage must not mutate operational authority or install a production service.

## Acceptance evidence

Each stage should produce a source-pinned execution manifest, raw instrument receipt, independently checked counters, deterministic output digest, resource-limit receipt, and limitations ledger. The same frozen requests must preserve exact result projection. Timing and environment readings remain separate from deterministic results.

Any candidate optimization must be selected from measured dominant costs, implemented one at a time, and compared against the unchanged baseline. A change that alters retrieval ordering, score bits, source bindings, traversal order, completeness semantics, or permission behavior requires a new explicit parity contract and may not be hidden as an economics-only change.

## Open questions for commissioning

- Which synthetic corpus scale is sufficient for a useful lifecycle measurement without consuming MONOLITH capacity?
- Which OS counters and allocator attribution are available and reproducible on the target Windows host?
- Should provider reopen cost include cold filesystem cache, warm cache, or both as separate conditions?
- What concurrency count and cancellation policy should be tested?
- What immutable publication behavior, if any, is actually needed by a future deployment?

No answers are assumed by this proposal. The engineering team should not execute these stages until the owner issues the applicable GE-05 commission and resource allocation.
