# IG-01M a002 · Negative-data and residual ledger

## Recorded negative evidence

- M-QC was attempted in R0 configuration with the isolated instrument and did not compile after the permitted three compile-only repair cycles.
- The final compiler diagnostic is E0308 in `tests/ig01m_posting_controls.rs:94`: a `BTreeMap<u32, usize>` key receives the `u64` exact bit-pattern value.
- Earlier compile failures remain preserved: two unstable cfg-expression attributes; three historical `#[path]` references resolving one directory too high; and the original posting-control JSON-array comparison type mismatch.
- The first supervisor preflight refused before cargo ran; one retry also refused because empty logs already existed. Both supervisor incidents and empty files are preserved separately.

## What was not tested

- No synthetic test body executed. M-QS and M-QA were not started.
- None of the 13 required measurement responsibilities produced a qualified observation.
- No SCALE 100K or LONGPROSE construction, query, golden suite, or replay ran.
- No scientific hypothesis was rejected; the result is incomplete instrument qualification.
- R3 borrowing semantics, serialization roundtrip, allocator accounting, error controls, stream geometry, restart/reuse, persistence and exact parity remain unqualified.

## Residual disposition

The Owner's three-cycle compile-repair allowance is exhausted. The binding stop rule applies. Do not proceed to synthetic or developmental execution under a002. The final type mismatch and the last compile receipt are retained. Any additional compiler repair requires a new explicit Owner amendment; this is not represented as a scientific negative result.

## Preservation

Attempt a001 remains unchanged. G:/H: remain attached to their prior image files and untouched. a002 I:/J: bounded volumes, build products, logs, receipts and source diffs are retained. No production or treatment work occurred.
