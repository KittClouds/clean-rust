# GF-06 Receipt Binding Amendment V01

Status: engineering evidence-schema amendment, issued after the first integrated replay.

The original frozen task and population contracts remain unchanged. A receipt review found that the first native output schema bound the source snapshot and consumer identifier but did not serialize each consumer's root, relationship mask, visibility bit, `k`, query digest, or exact score-order contract. That schema was insufficient for safe result reuse.

V02 receipts now bind those fields for every consumer. The query digest is SHA-256 over the 32 signed i16 query coordinates encoded little-endian in coordinate order. The score contract is exact signed i128 integer dot product, descending score, then ascending stable object identity. The enclosing receipt binds role, generation, snapshot ID, and complete source SHA-256.

Result reuse requires equality of the complete source identity and consumer dependency tuple. A changed source hash, generation, snapshot, root, query digest, relationship mask, visibility scope, `k`, or score contract invalidates reuse. The native `can_reuse_result` gate has regression controls for generation, query, and relation changes. A common-factor contract mismatch falls back to complete exact per-consumer scoring under one source acquisition and records the fallback reason.

The canonical candidate digest remains the frozen V01 byte contract and covers ordered candidate identity, exact score and witness steps. Consumer task metadata is bound in the full readable JSON receipt and its file hash, not silently added to the frozen candidate digest.

This amendment changes receipt completeness and reuse admission only. It did not change frozen population bytes, candidate ordering, query semantics, authorities, or selection. The complete native trial family was rebuilt and independently replayed under V02 receipts after the amendment.

## Regression evidence

- `engine::tests::common_factor_and_reuse_fail_closed_on_changed_dependencies`
- `scripts/verify_integrated.py`, which checks complete output fields and independently recomputes all candidates and shortest witnesses
- The V06 trial receipts and Python parity receipt

This is a synthetic admission contract. It does not establish production permission, concurrent disclosure linearization, durability, or lifecycle safety.
