# GENESIS Engineering Tracks · GE-01 / GE-02 / GE-04

Status: isolated development implementation; no production route has been switched.

## GE-01 · Coordinate Foundry

`genesis-coordinates` replays the byte-frozen QPS token boundary scanner only over documents
already returned as surviving retrieval candidates. It checks document ID, explicit source
revision, full-document byte binding, source length, and BLAKE3 content identity before emitting
literal query-token byte spans. The result is a retrieval anchor, not proof that a token caused the
score or that its context entails a semantic assertion.

`genesis-phoenix-adapter::PhoenixSourceMap` accepts a validated
`PhoenixStructuralSubstrateV1` and maps an anchor to the existing sentence, paragraph, and chapter
spans. It rejects invalid structures, overlapping sentence spans, stale source bindings, and
non-UTF-8-boundary anchors. No second chunker or persistent coordinate table is introduced.

`TokenByteSidecar` remains an in-memory differential candidate. It is not required by the retrieval
path, and no persisted token-to-byte artifact is produced.

## GE-02 · Graph Foundry

The frozen fixture is the r05 entity-v2 candidate selected by the owner:

```text
C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\graph-authority-v2\generations\0000000000000007-r1-rr2-g2-3b481353738b15c8-a1-n2-entity-v2.pgg2
SHA-256: 7a20f66d38de186dd37a9a2e210428189d71e2cbf207069d9495ec8b9a3d6b6b
```

The adapter checks the selected file SHA-256, opens it through Phoenix's verified mmap reader,
validates typed topology, and pins the topology and review-authority page digests together. The
current comparison covers the `.pgg2` `StructuralEdges` page only; it does not qualify semantic
relationship traversal or production graph authority.

The three representations are:

1. `GlobalEdgeScan`: canonical global edge list, scanned for each adjacency request.
2. `CsrGraph`: transient compact CSR built from the exact same validated nodes and edges.
3. `Pgg2Sidecar`: a versioned read-only mmap CSR file (`GENCSR01`, v1), created with create-new
   semantics and bound to the parent file SHA-256, parent generation hash, sorted node mapping
   SHA-256, review-authority snapshot BLAKE3, and both revisions. Open also requires the expected
   sidecar file SHA-256 and validates payload BLAKE3, offsets, endpoints, and canonical edge order.

Run the real fixture comparison from this workspace:

```powershell
cargo run --release -p genesis-phoenix-adapter --example qualify_r05 --offline
```

Pass an optional output path to retain the immutable sidecar. With no argument, the example creates
the sidecar in the system temporary directory, validates and uses it, then removes it. The example
compares exact traversal receipts for unconstrained exhaustion, `max_edges_examined` exhaustion,
and `max_frontier` exhaustion. It warms each representation five times, then alternates the three
providers over 75 rounds and reports median latency; only release measurements should be
interpreted as performance evidence.

## GE-04 · Living Evidence / `living-tms`

The first truth-maintenance kernel is DAG-only and rejects a cycle before inserting the new
justification. A justification records `Supports` or `Defeats`, a conjunctive list of cited claim
versions, and a separate list of direct input versions. Multiple justifications are disjunctive;
each individual justification requires all its cited claims and direct inputs to remain active.

Opposing live support and defeat produce `Contested`. Retraction recomputes only the affected claim
closure in topological order and is compared against a simple full recomputation reference. A
downstream artifact that directly consumed a retracted input is marked `NeedsRefresh`. An artifact
that cites a claim which remains supported through an alternate justification remains `Current`.

This is a deterministic dependency/evidence state model, not a truth oracle, authority system,
production schema, or Phoenix integration. Evidence provenance remains distinct from semantic
entailment and governance.

## Current verification boundary

The new unit checks cover UTF-8 byte replay, identity and revision mismatch, structural source-map
membership, mapped sidecar integrity, cycle rejection, conflicting polarity, incremental/full
recompute parity, and the `X = (A AND B) OR C` retraction case. The frozen W1-H/W1-E 7,120-query
golden gate remains authoritative for `genesis-core`; these additions do not change its frozen
source or tolerance.

No Phoenix Native, Kammi Link, KESTREL, GENESIS production retrieval path, authority state, or live
Library record is modified by these tracks.
