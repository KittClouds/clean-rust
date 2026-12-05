# GE-03I to GE-05 Engineering Inheritance v01

GE-03I exposes mechanisms through a bounded synthetic executable. It does not qualify complete lifecycle economics. GE-05 must separately measure and specify the following without treating v0 observations as general resource guarantees:

1. End-to-end request costs by stage, including fixture admission, hash verification, index open/query, source replay, structural correspondence, provider open/build, traversal, reverse permission check, and receipt serialization.
2. Aggregate source, structural, PGG2, sidecar, index, and receipt bytes read/written; distinguish bytes inspected from bytes actually resident or paged.
3. Peak and retained memory, allocator allocation/deallocation, mapped-file residency, and temporary copies.
4. Transient CSR construction cost versus parent-bound mmap sidecar open/reopen cost and shared pages.
5. Graph generation and authority snapshot pinning across the complete request.
6. Request cancellation, crash/interruption, partial receipt behavior, and restart recovery.
7. Atomic publication and verification requirements for future immutable generations.
8. Reader lifecycle and concurrent request/workspace ownership.
9. Stale source, index, structural, sidecar, PGG2, topology, and permission behavior.
10. Aggregate resource budgets under concurrent execution and supervision.

GE-03I's current source includes input file byte accounting and elapsed-time fields, but the Inspector binary was not built or run. The supervisor timeout smoke passed; the process-group memory cap control failed. Neither establishes memory ceilings, crash safety, multi-request stability, or atomic lifecycle behavior.

No GE-05 implementation is authorized by the GE-03I commission. Prepare a separate proposal only.
