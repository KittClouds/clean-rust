# GR-00 · Three-way reconciliation with R2 (2026-12-08)

Verdict: **`GR00_SISA_K0_HOLD`**. Readiness does not pass. No terminal population or benchmark was run.

## Intake

Archive `GR00-R2-b951eee3.zip`, SHA-256 `b951eee3…829827` as stated by the owner. Zip equals the delivered folder; all 11 listed files match the receipt; 23 of 23 tests pass on Python 3.13.15; the example output reproduces. The only change to the reference source from R1 is the removed term step. Copy: `reference/chatgpt-r2/`. R2's author had prior conceptual exposure and had seen the reported R1 step discrepancies (declared in its receipt).

`scripts/threeway_v04.py` labels column C "clean-room"; that label is wrong for R2 and was not used. R2 receipts are `GR00-THREEWAY-R2-A001*.json` and `GR00-R2-PROBES-A001*.json` (`-PREFIX` = before the fix below).

## Results (fresh Rust build)

| Population | Lines | A = B | A = R2 |
|---|---|---|---|
| h10-binders-v04 | 23 | yes | yes |
| h03-contexts-v03 | 19 | yes | yes |
| multictx-v04 | 35,041 | yes | yes |
| dev-population-v01 (superseded grammar) | 0 | yes | yes (same format error) |
| dev-population-v02 | 2,052 | yes | 11 lines differ |
| dev-population-v03 | 1,975 | yes | 8 lines differ |
| h01-direct-v03 | 11 | yes | 1 line differs |
| mutation fuzz, 5,856 malformed or altered expressions | 6,368 | yes | 137 lines differ |

In the fuzz, every differing line is a rejection on both sides: no input was accepted by one evaluator and rejected by another.

## Fixed: candidate and v03 defect (A04-C1, case R4)

A reserved head in term position, for example `(rel P@1 (a (property (ref Key))))`, returned `InvalidExpression:SYNTAX` from A and B. Amendment 04 sections 1.2 and R4 require `UnsupportedInstruction:<head>`. R2 was right. Fixed in `syntax.rs` and the v03 reference, with a test in `hardening_a03.rs`. fmt, clippy and 118 tests pass. This closed 12 fuzz differences. The earlier "A04-C1 closed" readiness evidence did not cover term position.

The H10 source manifest and the 15-class defect-injection receipt predate this change and must be regenerated before any freeze.

## Resolved by probe

Reserved type names `Event` and `Time` used as declaration types: all three agree.

## Open: owner decisions

| # | Question | A, B | R2 | Governing text | Recommendation |
|---|---|---|---|---|---|
| 1 | Order of literal domain members (changes `FIND` output order, which members an exhausted budget reached, and the registry digest) | by value: `u64:2, 9, 10`; `str:empty` first | by token bytes: `u64:10, 2, 9`; `str:empty` last | Contract says "sorted". Packet 6.3 says token bytes, marked **owner to confirm** | By value |
| 2 | A term where a proposition belongs, e.g. `(not (ref a))` (all of the 8 + 11 older-population lines, 94 fuzz lines) | `InvalidExpression:SYNTAX` | `TypeMismatch:TYPE_TERM` | Packet 3.3: a term wrong for an expression position is `TYPE_TERM`. Contract has no explicit rule | `TYPE_TERM` (change A and B) |
| 3 | A bare reserved word, e.g. `(not event)` | `UnsupportedInstruction` | `SYNTAX` | Amendment 04 defines a head as the first element of a compound expression, so a bare word is not one | `SYNTAX` (change A and B) |
| 4 | Which code is reported when an expression has several faults (the remaining fuzz groups appear to be of this kind; not each one was checked) | first met by their parsers | first met by its parser | Contract section 4 gives an order too coarse to settle it | Require rejection only; every terminal invalid case carries exactly one fault |

Under these recommendations, only decision 1 needs a new reference revision (R3); 2 and 3 are Rust and v03 changes.

## After the decisions

Rerun this comparison, regenerate the source manifest and defect injection, re-issue readiness, then write and freeze the terminal generator (floors 10,000 valid, 2,000 invalid, 2,000 metamorphic pairs) and the benchmarks.
