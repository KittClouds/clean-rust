# Frozen predictions: selection that looks across a step of the call code

Written after the acquisition counts below were seen and before any of the fresh tasks below were
generated. No arm using a `+` library has had its time looked at. Development only.

## The defect

A call is encoded as a fixed-width index into the library, so the definition that takes a library past
a power of two adds a bit to every call. Selection that adds one definition at a time and stops at the
first that does not help therefore stops at 2, 4, 8 or 16. Every compact library in `cross-a001` did
(4, 16, 2, 16, 8, 16, 16). `select_across` carries on to the next power of two and keeps what it added
if the length falls below the best so far. GR-04's code and selection are unchanged.

## Already observed (not predictions)

| Library | Inherited | Looking across | History bits after: inherited, across |
|---|---|---|---|
| `Am` | 4 | 4 | 660, 660 |
| `Bm` | 16 | 54 | 15,120, 14,508 |
| `Bsm` | 16 | 20 | 4,783, 4,744 |
| `ABm` (new B definitions) | 12 | 50 | 15,487, 14,624 |

## Fresh populations

| Set | Seed |
|---|---|
| `b` | 7300121 |
| `b-composed` | 7300122 |
| `familiar` | 7300231 |
| `compositions` | 7300241 |

## Predictions

Every arm runs under `N0`'s guide setting (`*`) and ratios are paired geometric means of time. The
working hypothesis is that description length is not search utility.

1. `Bm+*` / `Bm*` on `b` is at least 1.0: the extra 38 definitions do not pay for themselves.
2. `Bm+*` has at least `Bm*`'s correct count minus 2 on `b`.
3. `Bm+*` / `RPbm+*` on `b` is below 1, interval below 1.
4. `Bm+*` / `Bm*` on `b-composed` is between 0.7 and 1.3.
5. `ABm+*` / `Am*` on `compositions` is between 1.0 and 1.6: the larger accumulated library interferes
   more than the small one, and still keeps most of A's gain.
6. `Bsm+*` / `Bsm*` is within 0.10 of 1 on `b` and on `b-composed`.
7. `Bm+*` / `N0` is at least 1.0 on `familiar` and on `compositions`.
