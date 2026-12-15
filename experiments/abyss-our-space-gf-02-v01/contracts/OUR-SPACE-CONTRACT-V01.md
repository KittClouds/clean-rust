# Our Space contract v01 · Greenfield I

## Identity and evidence

Canonical identity is `(namespace, local_id)`. A revision is attached to that identity and is never inferred from a coordinate, label, matching text, or digest alone. A source binding carries object identity, revision, content digest, and byte length. Byte spans are half-open and must fit the bound source. Typed relationships carry direction, relationship type, scope, source binding, and span.

Authority and permission are explicit. A missing authority snapshot or denied permission cannot be promoted to an admissible observation. Incomplete sources produce `Unknown`; they do not produce a negative result.

## Requirements and representation

Every task names an operation, authorized scope, source snapshot, representation generation, required information fields, arithmetic contract, unknown policy, and work limit. A body declares its generation and capabilities. Admission checks exact generation and source-snapshot identity before operation capability. No universal distance is defined.

An exact score is exact only relative to its declared arithmetic. The initial numerical reference exposes two separate contracts:

- left-to-right binary64 products and additions, with separately rounded operations;
- exact dyadic summation of the exact binary64 input values.

These can disagree. Results preserve that distinction. Finite scores sort descending, with namespace-qualified candidate identity as the tie-break.

## Reference operations

- Typed graph reachability follows the declared relation types and edge direction, with explicit reflexive or nonempty-path semantics.
- The small-population Boolean closure is an independent Floyd–Warshall oracle.
- Strongly connected components use iterative Kosaraju over the authorized typed projection.
- Rooted forest ancestry, lowest common ancestor, and nonnegative weighted path length use explicit parent edges. Multiparent and cyclic inputs are rejected as trees.
- Exhaustive dot scoring checks dimensions, nonfinite values, overflow, deterministic ordering, and exact score bits.
- Exact dyadic dot products use a fixed bounded integer accumulator, then are independently checked with Python exact rational arithmetic on the frozen controls.

Finite verification establishes only the tested implementation behavior. It is not a proof of all mathematical claims, a real-archive qualification, or a candidate-body admission.
