# GR-04R held-out confirmation 1: outcomes

Predictions: [HELD-OUT-PREDICTIONS.md](HELD-OUT-PREDICTIONS.md), committed in `43210374` before the run. Receipts: `receipts/held-a001/`. Each population was run once.

| Id | Prediction | Observed (wall ratio against `G0`) | Outcome |
|---|---|---|---|
| P1 | held-w4: identical answers; ratio 0.95 to 1.05 | identical; `A-B2` 1.028, `A-every` 1.016 | met |
| P2 | held-deep7: `A-every` <= 0.75, `A-B2` <= 0.90, no loss | 0.645 and 0.871, none lost | met |
| P3 | held-dual7: `A-every` <= 0.80, no loss | **10.17**, none lost | **missed** |
| P4 | held-deep6: `A-every` >= 1.00; `A-B2` 0.95 to 1.15 | 1.378 and 1.081 | met |
| P5 | held-sparse16: identical answers; ratios 0.95 to 1.05 | identical; 0.865 and 0.846 | **missed on the ratio** |
| P6 | held-domain5: ratios 0.95 to 1.05 | 1.046 and 1.006 | met |
| P7 | pooled `A-every` geometric ratio above 0.75 | 1.166 (total 2.93) | met: the objective is not reached |

## Diagnosis

**P3.** On conjunction-of-disjunctions targets a disjunctive definition covers the target almost whatever its arguments, so goal compatibility stops being selective. With all 99 candidates, `near-miss-product` built 8.8 million signature combinations against 38 thousand for `G0` (271 ms against 4.8 ms per task). The two-definition-shape library `B2` was safe (0.902).

**P5.** `G0` and the adaptive arms did identical work: the same 886 survivors and 10,486 programs. The difference is all in K0 verification time (0.86 s against 0.72 s). The stated noise floor of 4% was wrong. **Wall ratios within about 15% of 1 on verification-dominated populations are not evidence of a difference.** Arm order was rotated, which keeps each arm's predecessor fixed; later runs shuffle it.
