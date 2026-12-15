# GR-00 · Owner decision on step accounting (2026-12-08, prospective)

Status: owner decision, recorded prospectively. Historical receipts are preserved and are not re-baselined.

## Decision

**Ambiguity item 67 governs.** Terms are not separately charged.

Counting rule:
- One step per canonical proposition visit.
- One step per quantifier member iteration.
- One step per FIND candidate.
- The FIND wrapper and term resolution consume no additional logical steps.

## Relation to other texts

- Frozen packet section 10.2 (charging terms) is superseded for step accounting by this decision. The packet itself is unchanged.
- Contract V02 section 8 ("expression-node visit") is read through this decision: terms are not expression nodes for step accounting.

## Consequences

- Rust K0 candidate (A) and v03 reference (B): unchanged for this discrepancy, per the owner.
- ChatGPT reference (C): to be corrected in the R2 package, which the owner reports has passed all 23 tests. R2 has not been verified in this session because it has not yet been provided on disk.
- The three-way comparison is to be rerun with R2 and a freshly built Rust runner. The R1 receipts (`GR00-THREEWAY-CHATGPT-C-*-R1-V01.json`) are preserved as history.
