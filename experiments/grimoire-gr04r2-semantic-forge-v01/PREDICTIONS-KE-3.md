# Rung III predictions, frozen before the fresh tasks were generated

Fresh sets: B `7330101` (192), composed B `7330102` (192), familiar `7330103`, compositions `7330104`.
Arms: `receipts/cr-arms.txt`, five histories, bodies from `receipts/cr-bodies-a002/libraries.jsonl`, two
timing repeats. Ratios are paired geometric means of task time, averaged over histories.

Names: **R1** `@s7/4:A.preq,AB.util,AB.archive`; **R2** `@s7/4:A.preq,AB.preq,AB.plain`; **late**
`@s7/5:` with R1's bodies. Basis: simulation and a check run on exposed tasks, so figures for sets like
those are expected to be somewhat optimistic.

| # | Prediction |
|---|---|
| 1 | B: R1 against `AB.util` within 0.90-1.10 (recruitment does not improve on B's best single body) |
| 2 | B: R1 against `AB.preq` at most 0.95; R2 against `AB.preq` within 0.90-1.03 |
| 3 | Composed B: R1 against `AB.util` at most 0.75 |
| 4 | Composed B: R1 against `AB.preq` at most 0.95; R2 against `AB.preq` within 0.85-1.03 |
| 5 | Composed B: R1 has at least 3 more correct answers per 192 than `AB.util` |
| 6 | Familiar: R1 against `AB.preq` at most 0.65 |
| 7 | Compositions (the guardrail): R1 against `A.preq` at most 1.05, and `AB.util` against `A.preq` above 1.10 |
| 8 | B: R1's correct answers within 2.0 per 192 of `AB.util`'s, and no more than `AB.preq`'s |
| 9 | B: late is slower than R1 (late against R1 at least 1.05) and has at least as many correct answers |
| 10 | `/x` returns R1's survivors on every task and arm, and is no faster than 0.97 of R1 |
| 11 | B: the predicted-work gate against the size gate within 0.93-1.07 |
| 12 | B: without the gate (`all/4`) R1's bodies are slower (R1 against it at most 0.97) |
| 13 | Composed B: ordered bodies are no slower than the union alone (`s7/4:AB.util,AB.archive` against `s7/4:AB.archive` at most 1.05) |
| 14 | `N0b` against `N0` within 0.93-1.07; no search is incomplete; every identified answer stays identified |

Not predicted: how much of the hindsight gap is recovered on fresh tasks, and the own-history arms.
