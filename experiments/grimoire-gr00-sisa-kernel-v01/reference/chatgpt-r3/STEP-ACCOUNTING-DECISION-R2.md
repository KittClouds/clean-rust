# GR-00 step accounting clarification (R2)

Recommended owner decision: item 67 governs the logical evaluation budget, superseding the provisional term-charging wording in packet section 10.2.

- One step per canonical proposition node visited.
- One additional step per quantifier member iteration.
- One additional step per FIND candidate attempted.
- No separate step for term resolution, role labels, structural syntax, or the FIND wrapper.
- Validation, canonicalization and hashing are not evaluation steps.
- Zero budget is permitted; accepted steps alone count. An incomplete operation must not be reported as a completed UNKNOWN.
- Keep the existing Rust candidate and v03 reference unchanged for this accounting discrepancy. Preserve all previous receipts and use a new attempt identity for R2 comparison.

This is a logical work counter, not a CPU-cost model. Term resolution and arity-dependent work belong in the performance measurements.

The original packet is retained byte-for-byte. This clarification is separate and must be recorded by the owner as governing before qualification. R2 does not establish terminal readiness.
