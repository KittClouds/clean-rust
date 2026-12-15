# GF-05 Generation and Authority Contract v01

Status: frozen before candidate implementation. Every published generation is immutable and typed by three independent identities.

## Identity layers

1. Content identity is the exact payload bytes plus SHA-256 and length.
2. Computational identity binds operation/version, parameters, configuration, resolved dependency identities and values, negative lookup dependencies, and arithmetic semantics.
3. Authority identity binds source revisions, parent generations, branch, scope, permission epoch, visibility, evidence obligations, and disclosure policy.

Equal payload digests permit byte reuse only. They do not imply computational applicability, current permission, evidence validity, or equal branch authority.

## Manifest binding

A generation manifest records schema version, campaign, branch, stable identity map, source snapshot and digests, parent generation(s), complete mutation receipt digest, operation and representation versions, configuration/dependency signatures, relationship policy, score/arithmetic contract, required outputs, deterministic tie rule, evidence dependencies, permission and disclosure epoch, retained computational bodies, content hashes, and integrity metadata.

Canonical serialization is versioned and hashed. A generation ID is the SHA-256 of its canonical manifest. A changed manifest field creates a new generation even when payload bytes are identical.

## Reader and publication rules

Readers pin one verified generation identity and read only payloads named by that manifest. Before delivery they recheck current permission and evidence scope. Historical pinning does not bypass present authorization. Mixed-generation combinations require a declared parent/merge contract and exact cross-body compatibility checks.

Publication requires a complete mutation receipt, validated manifest, verified payload digests, compatible body contracts, valid evidence bindings, authorized scope, and the expected branch head. A stale expected-head request is rejected. Commit markers are immutable; publication linearizes only when the complete verified commit marker becomes atomically visible. Staging or incomplete markers are never current.

Branch creation retains parent lineage. Divergence creates independent branch heads. Merge is a new generation with both parents, an explicit conflict policy, and revalidated outputs. No implicit last-writer-wins merge is admitted.

## Retention and recovery

Historical payloads remain while current roots, retained roots, branches, reader pins, restoration obligations, or policy require them. Retirement is a state transition, not deletion. Reclamation requires a verified reachability and pin census. Restoration creates and verifies a new generation; it does not rewrite historical identity.

Process-exit controls do not establish operating-system crash or power-loss durability. Unsupported atomic filesystem behavior, hash failure, missing payloads, stale locks, failed recovery, or missing permission authority causes a closed refusal.
