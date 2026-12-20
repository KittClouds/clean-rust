# Transfer predictions 1

Written before any arm was run on the populations below. Development only; no terminal seed.

## Populations

| Set | Source | Seed | Tasks |
|---|---|---|---|
| `independent` | `independent/generate.py`, written by an isolated agent from `independent/SPEC.md` | 4821907 | 192 |
| `compositions` | `transfer::compositions`: unhistoried compositions of the history's templates, written with knowledge of them | 8675311 | 64 |
| `familiar` | fresh seeds of the `w4`, `deep6`, `deep7`, `dual7` and `wide7` generators the library was developed against | 5550123 | - |

## Arms

`G0` inherited no library; `S0` guided no library; `N0` `S0` with the guide off above 40 atoms;
`H109` bounded probe over all history candidates; `H4` the four selected definitions; `RS0..2` random
definitions with the same connective tree, negations, parameter count and constants; `RP0..2` also
with the same argument pattern in every atom; `R4S0..1` as `RS` for the four; `RF0` connectives redrawn;
`U0..1` candidates of histories built from random templates; `A` adaptive: the `H109` probe only when the
task's size bound is 7, guide off above 40 atoms. History seed `0x6704_8001`, unchanged.

The two adaptive thresholds come from the exposed forge run (library slower at bounds 5 and 6, guide
slower at 55 atoms). No threshold uses a task from these populations.

## Metric

Geometric mean over tasks of `(search_us + cert_us)` of the arm over the same for `S0`, medians of the
repeats; totals beside it. "Random" means the geometric mean of the three `RS` (or `RP`) ratios.

## Predictions

| # | Claim | Confidence |
|---|---|---|
| T1 | `independent`: `H109`/`S0` is between 0.90 and 1.30. No clear transfer gain. | medium |
| T2 | `independent`: `H109` is within 15% of the `RP` random mean (ratio `H109`/`RP` in 0.85 to 1.15): history content is not distinguishable from matched random content. | medium |
| T3 | `compositions`: `H109`/`S0` at most 0.75. | medium |
| T4 | `compositions`: `H109` is faster than every one of `RS0..2` and `RP0..2`. | low |
| T5 | `independent` shallow stratum: `H109`/`S0` between 0.97 and 1.03. | high |
| T6 | `independent`: `H4`/`S0` above 1.0. | medium |
| T7 | `independent`: `A`/`S0` at most 1.02 (geometric), and `A`/`N0` at most 1.10. | medium |
| T8 | `compositions`: `U0` and `U1` both at least 0.90 of `S0`. | medium |
| T9 | On every reference-identified task no arm reports a unique program inequivalent to the target. | high |
| T10 | `independent`: the hindsight choice between `S0` and `H109` per task gives at most 0.90. | medium |
| T11 | No arm other than `G0` ends incomplete on a task where `S0` completes. | medium |
| T12 | Incremental repair on `independent` tasks: repair/recompute below 1 at 1 and 4 changed records, above 1 at 64, so the rule "repair up to 8 changed records, else recompute" never costs more than 1.3 times the better choice. | medium |
| T13 | `familiar`, `deep7` family: `H109`/`S0` at most 0.6, and `H109` faster than every `RS` and `RP` library. | medium |
| T14 | `familiar`, `wide7` family: `H109`/`S0` at most 0.05. | medium |

The independent author was not blind: memory index lines with earlier GR-04 results were in its
context (`independent/AUTHOR-NOTES.md`).

A missed prediction is reported as missed. Nothing is rerun to change a verdict.
