# GR-00 · R2 comparison, attempt 2 (after owner decisions B2 and B3)

Verdict: **`GR00_SISA_K0_HOLD`**.

Decisions 2 and 3 of `GR00-OWNER-DECISION-RECORD-2026-12-08-B.md` are applied to the Rust candidate and the v03 reference. fmt, clippy and 119 tests pass. Receipts: `GR00-THREEWAY-R2-A002.json`, `GR00-R2-PROBES-A002.json`.

- A = B on every population.
- A = R2 byte for byte: v02, v03, h03, h10 binders, multi-context; v01 gives the same format error.
- h01 and the four ordering probes differ only in domain member order. Expected until R3 (decision 1).
- Fuzz: 97 lines differ, all rejected on both sides.

## Correction to the first record

It described all 94 `SYNTAX` against `TYPE_TERM` fuzz lines as a term in proposition position. Only 31 were. The other **63 are the reverse**: a proposition form where a term belongs, e.g. `(equal (not true) (ref a))`. These can be single-fault inputs, so decision 4 does not cover them, and decision 2 did not name them.

## Open decision 5

A proposition form where a term belongs: A and B report `InvalidExpression:SYNTAX`; R2 reports `TypeMismatch:TYPE_TERM`. Recommendation: `TYPE_TERM`, matching decision 2 in the other direction. It changes the Rust candidate and v03, not R3.

The remaining 34 fuzz differences appear to be multi-fault inputs (decision 4); not each was checked.

## Deferred

Source manifest and defect-injection regeneration wait for decision 5, because it would change the source again.
