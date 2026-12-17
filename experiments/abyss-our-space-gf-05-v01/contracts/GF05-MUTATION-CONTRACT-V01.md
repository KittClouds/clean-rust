# GF-05 Mutation Contract v01

Status: frozen before candidate implementation. Scope: synthetic directed weighted graphs, ranking populations, page bodies, dependencies, evidence, permissions, and branch transitions.

## Mutation receipt

Each receipt binds the exact predecessor generation, complete ordered edit list, source snapshot hash, stable identity map, operation and configuration IDs, relation policy, arithmetic/score contract, evidence dependencies, permission epoch, and deterministic output contract.

The receipt digest is computed over canonical field order and length-delimited values. An absent, malformed, stale, partial, duplicate-sequence, or digest-mismatched receipt is not an empty delta. Such input is refused or sent to the full reconstruction path.

A batch is evaluated against both old and new admitted states. For edge edits with fixed vertices, the conservative changed-pair region is the union over edits (u,v) in the delta of Anc(old union new, u) x Desc(old union new, v); ancestor and descendant sets include their root. Candidate code must prove every changed reachability or nonnegative shortest-distance pair lies inside the compiled region.

## Edit classes

- Directed edge insert/delete.
- Nonnegative edge-weight increase/decrease.
- Vertex or candidate insert/remove.
- Numerical payload replacement.
- Query, basis, codec, arithmetic, or score-contract change.
- Dependency resolution or dependency-value change, including absent lookups.
- Evidence revision or invalidation.
- Permission epoch or disclosure-scope change.
- Branch creation, divergence, and explicit merge.

Fixed-universe algorithms reject identity-map changes. They may return a lawful reconstruction request, but must not silently extend an old index.

All weights are nonnegative u32. Distances are checked u64 plus explicit infinity. Reachability is Boolean and remains distinct from witness, evidence, or entailment. Candidate scores use exact signed integer dot products in i128 and total order (score descending, canonical identity ascending).

## Structural repair obligations

Insertion and weight decrease may use Boolean or min-plus outer updates under the exact fixed-map contract. Deletion and weight increase are not algebraic inverses. Tight-path survival must test source-rooted reachability in the new tight-edge graph; local incoming tight-edge counts do not certify support, especially across zero-weight SCCs.

A row may be reused only if the declared transition proof establishes unchanged answers and applicable witnesses. Equal distance does not imply equal witness or evidence.

## Numeric repair obligations

The cumulative distinct changed-identity set is measured from the exact anchor. The dirty-count reserve may reuse the anchor top-(k+r) only while the distinct dirty count is at most r.

The ranking frontier contains every current known candidate whose deterministic total key is at least the original anchor boundary. Every changed candidate is reevaluated, including candidates previously below the boundary. Exact ordered top-k is certified only when the frontier has at least k members and all omitted unchanged identities are still below the boundary. A cap never deletes an above-boundary identity without a replacement certificate; otherwise complete refill or reconstruction is required.

Membership, ordering, exact scores, witness recovery, and evidence delivery are separate output obligations. Query, population, identity map, score arithmetic, configuration, authority, evidence, and permission changes invalidate only the certificates whose binding fields changed; no stale certificate is silently reused.

## Admission and refusal

Unknown mutation completeness, generation mismatch, arithmetic overflow, malformed payloads, unsupported mapping changes, missing authority, unverified evidence, or exhausted resource budget must fail closed, reconstruct lawfully, or return explicit unavailable. Counters and logical bytes are not physical I/O.
