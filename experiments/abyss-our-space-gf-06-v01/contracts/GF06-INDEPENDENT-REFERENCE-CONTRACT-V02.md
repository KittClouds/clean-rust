# GF-06 Independent Reference Contract V02

This is a versioned receipt-schema extension to `GF06-INDEPENDENT-REFERENCE-CONTRACT-V01.md`; the V01 source remains preserved. The campaign's frozen task and population contract are unchanged.

Each consumer result now carries its consumer ID, root object identity, authorized relation mask, visibility bit, `k`, exact query SHA-256, score-order contract, reachable count, and complete ordered top-k result. The receipt header binds the exact role, generation, source snapshot ID, and source SHA-256. Every selected result carries exact integer score and a deterministic shortest positive-path witness with edge identity, relation and endpoint identities.

The query digest is SHA-256 of 32 signed 16-bit little-endian query coordinates in order. Score arithmetic is exact signed i128 mathematical integer arithmetic. Ordering is descending score and then ascending object ID. Structural traversal is directed and relationship-filtered; every visited edge and endpoint must satisfy the consumer scope. The root is excluded under the non-empty-path rule.

The frozen canonical digest continues to cover the ordered candidate and witness records as defined in V01. The full JSON receipt covers the consumer task metadata and is preserved separately with its file SHA-256. Reuse is permitted only for exact equality of source identity and consumer dependency identity; otherwise the old result is stale and must be recomputed or refused.

The native common-factor path uses the exact frozen split: 24 shared query coordinates plus 8 consumer-local residual coordinates. If the shared factor precondition is false, the runner takes exact full-width scoring and emits an explicit fallback reason. No unsupported approximate path exists.

The V06 results replay all six frozen population generations and three native strategies, five times each. The Python verifier independently computes BFS, exact integer dot products, total-key top-k, shortest witnesses, query binding, and the canonical digest.
