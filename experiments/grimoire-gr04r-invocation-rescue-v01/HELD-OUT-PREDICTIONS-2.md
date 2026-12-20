# GR-04R held-out development confirmation 2: predictions

Written and committed before any `fresh-*` population was generated. Development seeds, author's generator, AI-only review: not a terminal test.

## Mechanism under test

`A-probe-every`: primitive search to cost 4; then all relevant candidate definitions, goal-compatible calls only, to cost 3; then the primitive search in full. It was designed after confirmation 1 falsified the unbounded form (`HELD-OUT-RESULTS.md`, P3), using development seeds only.

Also run: `G0`, `A-B2`, `A-probe-B2`, `A-every` (to see whether the falsification repeats).

History seed `0x67047001`. Task seeds: `fresh-w4` `0x67047100`, `fresh-deep6` `0x67047104`, `fresh-deep7` `0x67047105`, `fresh-dual7` `0x67047106`.

Ratios are wall time against `G0`, median of three, arm order shuffled per task. Differences within 15% of 1 are treated as timer noise.

## Predictions

| Id | Population | Prediction for `A-probe-every` |
|---|---|---|
| Q1 | fresh-w4 | answers identical to `G0` on every task; ratio in [0.85, 1.15] |
| Q2 | fresh-deep7 | ratio <= 0.75; no lost answer |
| Q3 | fresh-dual7 | ratio <= 1.15; no lost answer; `A-every` above 2.0 |
| Q4 | fresh-deep6 | ratio in [0.95, 1.30]; at most 2 lost answers |
| Q5 | four pooled | total ratio in [0.80, 1.05]; geometric ratio above 0.75 (objective not reached) |

A missed prediction is reported as missed. No further mechanism is tried on these seeds.
