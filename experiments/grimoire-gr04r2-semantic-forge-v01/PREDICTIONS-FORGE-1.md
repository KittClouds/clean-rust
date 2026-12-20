# GR-04R2 predictions for the unseen `forge-*` populations

Written before any of them was generated or run. Implementation frozen at the commit that contains
this file. One run; no tuning on these populations before the outcomes are recorded.

## Populations

History `0x67048001`. Task seeds `0x67048100`, `..104`, `..105`, `..106`, `..107`, `..108`, `..109`.

- Primary mixed workload: `forge-w4`, `forge-deep6`, `forge-deep7`, `forge-dual7` (the four kinds of
  GR-04R's `fresh-*` confirmation).
- Adverse, reported separately and never pooled with the primary: `forge-wide7` (five entities),
  `forge-sparse7` (16 worlds), `forge-noisy7` (one observation inverted).

## Arms

`G0` inherited goal-directed, no library. `G1` inherited probe with every definition. `S0` guided, no
library. `S1` guided probe with every definition. `F0` flat families then `S0`. `SLall` guided with
every definition always. Confirmation is K0 per world (`K0`) or the certified body (`cert`).
Time is the median of five repeats; ratios are geometric means of per-task ratios and ratios of totals.

## Predictions (primary mixed workload unless stated)

| # | Prediction |
|---|---|
| P1 | The certified body agrees with K0 in status and step count on every survivor of every arm (0 disagreements). |
| P2 | `S0` and `F0` return exactly `G0`'s programs on every task, adverse populations included (0 differences). |
| P3 | `S0/cert` against `G0/K0`: geometric ratio at most 0.30, total at most 0.35. |
| P4 | `S0` against `G0`, search only: total at most 0.65. |
| P5 | `S1/cert` against `S0/cert`: geometric ratio between 0.72 and 0.90, so **the 0.75 objective is not met against an equally optimised no-library comparator**; total between 0.70 and 0.92. |
| P6 | `G1/cert` against `G0/cert` (inherited search, certified): geometric ratio at most 0.78. |
| P7 | `F0` against `S0`, search only, on `forge-w4`: total at most 0.60. |
| P8 | `forge-wide7`: `S0` search total against `G0` is at most 0.65. |
| P9 | `forge-sparse7`: the guide loses most of its advantage, `S0` search total against `G0` at least 0.80. |
| P10 | `forge-noisy7`: a bounded obstruction is certified for between 35% and 85% of tasks, and `S0` search total against `G0` is at most 0.60. |
