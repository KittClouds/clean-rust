# Requirement / operation matrix · v01

| Requirement | Required binding or rule | Reference operation | Failure behavior | Evidence in this flight |
|---|---|---|---|---|
| Canonical identity | Namespace plus local identity | Contract equality/order | Different namespaces remain different | Unit control |
| Revision integrity | Object, revision, digest, byte length | `SourceBinding::validate` | Mismatch rejected | Unit control; synthetic fixtures |
| Source spans | Half-open UTF-8 byte coordinates within byte length | `SourceByteSpan::new`, provenance validation | Invalid span rejected | Unit controls and generated edges |
| Typed relationships | Type, direction, scope, provenance | BFS, closure, SCC | Out-of-scope type unsupported | Directed/cyclic fixture controls |
| Permission and authority | Granted permission and pinned authority snapshot | Reachability admission | Denied or unavailable is refused | Denied and unavailable controls |
| Source completeness | Explicit complete/incomplete state | Reachability | Incomplete becomes unknown | Incomplete graph control |
| Source generation | Exact source snapshot on request and graph | Reachability and body admission | Stale snapshot rejected | Stale snapshot control |
| Tree ancestry | Single-parent acyclic forest | Rooted forest | Multiparent/cycle rejected | Unit controls |
| Weighted tree path | Finite nonnegative edge lengths | Rooted forest path length | Overflow rejected | Overflow control |
| Numerical score | Fixed binary64 operation order | Exhaustive score | Nonfinite/dimension/overflow errors | Unit controls |
| Deterministic ties | Candidate identity ascending | Score ordering | No implicit unstable tie | Unit control |
| Exact numerical check | Exact dyadic product sum | Fixed-limb accumulator + Python `Fraction` | Accumulator overflow explicit | Five independent controls |
| Geometry-specific organs | No geometry selected in GF-00/GF-01 | Not executed | Deferred to GF-02 onward | Explicit HOLD |
| Fixture loading and recovery | Reject malformed or interrupted persisted fixture input | No fixture-file loader exists in this flight | Not exercised; generated fixtures are constructed in memory and JSON is output-only | Explicitly deferred, not passed |
