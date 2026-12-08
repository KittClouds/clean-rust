# GR-00 SISA-K0 · Qualification (2026-12-08)

## Disposition: `GR00_SISA_K0_ENGINEERING_QUALIFIED`

Historical HOLD records are preserved. The kernel is frozen at commit `2106f34e` (identities in `manifests/terminal/GR00-TERMINAL-FREEZE.json`). No push, merge or tag.

## Terminal attempt a001 (the only one)

Seed drawn after the freeze commit; ledger in `runs/terminal-a001/`.

| Gate | Result |
|---|---|
| 10,000 valid programs against the oracle (A, B, C) | all pass |
| 2,000 invalid programs, one fault each | all rejected with the expected diagnostic |
| 2,000 metamorphic pairs | all pass |
| 60 format files | all exit 2, no output |
| A, B, C output | byte-identical on all four files |
| Candidate replay | byte-identical |
| Semantic identity uniqueness | 9,678 distinct of 9,678 completed counted programs |
| Injected defects (receipt V06, same sources) | 15 of 15 detected, control passes |
| Rust tests, clippy, fmt | 124 pass, clean |

## What this does and does not establish

- It establishes conformance of three evaluators to the written contracts on this population.
- The declaration and numeric conventions in owner decision record C were reconciled **after** differential exposure. Agreement on them is not independent.
- C was separately authored with disclosed prior exposure; B shares A's lineage; the generator, oracle and corrections are by the same agent. Review is `ai_only`.
- Identity digests are checked by three-way agreement and tests, not by the oracle.
- That no write or effect occurred outside authorized locations is **not** independently verified (matrix OG-28.E7, E8).
- Representational matrix rows are accepted as nonblocking by the owner.

## Benchmarks (A5)

`runs/benchmark-a003/measurements.tsv` (attempts a001 and a002 aborted on oversized benchmark inputs and are kept). Release build, rustc 1.96.0, AMD Ryzen 7 5800X3D, 32 GB, one run, machine not isolated.

| Operation (median) | Value |
|---|---|
| Registry lookup, 10 to 10,000 predicates | 20 to 100 ns |
| Atomic ASK end to end (validation, identities, evaluation) | 16 to 26 µs, 227 allocations |
| ASK, 300 distinct operands | 2.2 ms |
| Quantification, domain 256 / 4,096 | 0.40 ms / 78 ms (positive); 0.67 / 157 ms (contradictory) |
| FIND, domain 4,096 | 76 ms / 158 ms |
| Publication with registry copy, 10 / 10,000 predicates | 11 µs / 6.4 ms |
| Historical snapshot access | 2 ns |
| Peak heap over the benchmark | 6.8 MB; no persisted bytes |
| Contexts 1 to 256 | no measurable effect on atomic ASK |

**Bottleneck, reported and not addressed:** quantification and FIND time grows much faster than domain size (16 times the domain, about 190 times the time). Evidence lookup time grows with the number of admitted records, which fits a scan per member. This is a hypothesis for later engineering.

Not measured separately: evaluation apart from validation and hashing (the evaluator is not public), process launch, concurrency. "Cold" is a single first call.

## Artifact mapping for names the directives requested

| Requested | Held in |
|---|---|
| Terminal readiness receipt | `GR00-TERMINAL-CONTRACT.md`, freeze record |
| Terminal population manifest, exposure ledger | `runs/terminal-a001/` |
| Identity sensitivity receipt | tests in `hardening_a02.rs` (14 coordinates) |
| Context isolation, rejection atomicity receipts | tests, `h03-contexts-v03.gr00`, directed terminal cases |
| Hardening completeness matrix | `GR00-K0-COMPLETENESS-MATRIX-V01.json` (not rewritten) |
