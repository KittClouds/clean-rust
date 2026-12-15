# Structural contract · ABYSS GF-02 · v01

## Scope and identity

This contract governs only the standalone GF-02 synthetic structural experiment. It inherits GF-01's namespace-qualified object identities, immutable source snapshots, typed directed edges, explicit generations, exact-versus-unknown policy, and metadata-only boundary. Population identity is frozen by `results/gf02/POPULATION-MANIFEST-GF02-V02.json`; fixture hashes and role partitions are mandatory inputs to replay.

An object is identified by its fixture-local integer ID under the fixture's frozen identity base. A relation is a directed, typed edge carrying its synthetic source identity and weight. A candidate body must name its source snapshot, generation, graph projection, supported task, arithmetic, and resource envelope. A body from another generation cannot answer the task.

## Task contracts

1. **Reachability decision:** exact, directed, nonempty-path result unless a task explicitly requests reflexivity. A0 CSR BFS is the general cyclic reference. Topological order can reject impossible DAG orderings; it is not a cyclic-graph index.
2. **Enumeration:** return the exact reachable object set for the declared projection. A decision index alone does not imply enumeration or witness capability.
3. **Witness recovery:** return a source-edge sequence whose endpoints and direction replay against the exact frozen fixture and whose path establishes the requested reachability. Report edge/source IDs and delivery size; do not equate reachability with evidence or entailment.
4. **Forest ancestry:** tree interval/polynomial and LCA bodies require one rooted forest parent per non-root object. Multiparent or cyclic graphs are rejected or declared inapplicable.
5. **DAG bodies:** residual signatures, canonical reachable interval unions, and chain-suffix representations require a validated DAG projection and a single exact generation. Candidate construction must respect guarded byte/work limits and may refuse explicitly.
6. **Weighted distance:** the input must be an admitted undirected path in a rooted tree. Sparse weighted L1 and square-root-weight L2-squared are declared separately. Positive edge weights produce a strict metric on the tree; zero-weight edges produce a pseudometric. No distance is assigned to a non-tree graph by these bodies.
7. **Typed composition:** only the explicitly declared relation-type composition may be traversed. Unrestricted connectivity across types is outside this contract.

## Lifecycle

An edit creates a new immutable generation. Old-generation answers cannot be mixed with new-generation state. The GF-02 implementation demonstrates full-rebuild fallback and charges old/new overlap bytes. It does not define an incremental update algorithm or claim deletion/append asymmetry. Until incremental invalidation is separately implemented and verified, a changed source snapshot requires full reconstruction or an explicit refusal.

## Admission and correctness gates

- No structural or evidence-delivery mismatches are tolerated in an admitted arm.
- Every fixture is identity- and digest-checked before analysis. Independent parity is required for decisions, enumeration, weighted distances, witnesses, mutation fallback and typed composition where applicable.
- Candidate, graph and fixture storage ceilings are 512 MiB each; chain/interval work is bounded at 100,000,000 units; monitored process private memory is capped at 2 GiB for this campaign. A ceiling refusal is recorded as unavailable capacity, never as a negative scientific result.
- Cyclic graphs remain in A0 BFS coverage. DAG/forest-specific bodies do not silently approximate or cross graph domains.
- Missing authority, incomplete source information, or unobserved population members remain unknown. Synthetic parity does not prove complete ORRÆNIX census or scientific qualification.

## Admission statement

GF-02 supports a workload-specific experimental frontier only. It does not admit a universal structural body, production component, semantic interpretation, or GF-03 continuation. The result remains **HOLD** pending separate scientist review.
