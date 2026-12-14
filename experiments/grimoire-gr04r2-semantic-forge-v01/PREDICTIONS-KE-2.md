# Rung II predictions, frozen before any fresh task is generated

Basis: the exposed development sets (`receipts/al-dev-*-a001`, libraries from `al-select-a003`, three B
histories). The fresh run uses libraries from `al-select-a004`, five B histories, and these seeds: B
`7320101`, composed B `7320102`, familiar `7320103`, compositions `7320104`. `AI`-only work, one machine.

Ratios are paired geometric means of search plus confirmation, below 1 faster, aggregated over histories.
"Against `preq`" pairs each library with the same history's description-length library. Correct and new
wrong answers are means per library over 192 tasks.

| # | Prediction |
|---|---|
| 1 | B libraries against `N0` on B: `util` 0.68-0.82, `joint3` 0.70-0.84, `preq` 0.75-0.90 |
| 2 | On B against `preq`: `util` at most 0.93 and `joint3` at most 0.95 |
| 3 | `util` is faster than `preq` on B in at least 4 of the 5 histories |
| 4 | The fanout penalty buys nothing: `fan4` against `preq` on B within 0.94-1.06 |
| 5 | The scoring-task refusal does not carry over: `safe` has no fewer than `preq`'s new wrong answers minus 1.0 |
| 6 | The speed is not free: `util` has at least as many new wrong answers as `preq`, and no more correct answers |
| 7 | Accumulated libraries on B: `AB.util` against `AB.preq` at most 0.93 |
| 8 | Familiar tasks: `AB.util` against `AB.preq` at most 0.70, and `AB.util` against `N0` at most 0.50 |
| 9 | Familiar tasks: `A.util` alone against `N0` at most 0.60, `A.preq` alone at least 0.70 |
| 10 | Composition tasks show no advantage: `AB.util` against `AB.preq` within 0.85-1.20 |
| 11 | `N0b` against `N0` within 0.93-1.07 on every set |
| 12 | No search is incomplete |

Not predicted: whether the 0.75 development objective is met (`util` was 0.749 on development, inside its own
noise), and composed B, which is 64 tasks with intervals wider than the differences between rules.

Known limit of the A-family sets: the familiar and composition generators draw from a small space, so many
tasks share a hidden program (not a task) with a scoring task. The fresh report splits them.
