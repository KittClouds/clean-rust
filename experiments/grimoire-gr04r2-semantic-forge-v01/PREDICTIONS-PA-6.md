# Predictions, rung V closeout (frozen before the closeout populations exist)

Committed before any of these seeds is generated. Exposed, and not used here as evidence: every seed in
`PREDICTIONS-PA-5.md` and the ledger in `GR04R2-CHARTER.md`. Fresh, unused before this file: B `7360101`
(192), familiar A `7360103`, A compositions `7360104`, and two independent composed populations
`7360201` and `7360202` (192 each, `compositions_b.py --per-source 96`). Environment C is not built.

Development evidence the predictions rest on (not re-used as evidence):
- `dv-invocation-a002`: on the scoring stream (448 tasks, 137 + 136 + 40 that the primitive levels do not answer),
  the recorded library answers 125 correct, 17 wrong with 19.26M ops; without the five-parameter definition 128,
  14 with 1.65M ops; arity budget 100 gives 128, 14 with 2.04M ops; uniform cap 100 gives 126, 16 with 2.98M ops;
  demand-compatible selection is identical to full.
- `dv-fresh-a002`: composed H/F witness 0.80 (paired absolute saving 22 ms, interval excludes 0 on composed,
  geometric interval touches 1); H/M 0.90; H/R 1.06.

## Invocation, on the fixed recorded library

Stream: B `7360101`, composed `7360201` and `7360202`, compositions `7360104`, after the primitive filter.
Library-only answers at `PROBE`, as `Stream::answers`. Work is `sig_ops`.

| # | Claim | Refuted if |
|---|---|---|
| I1 | Arity budget 100 uses at most 0.25 of full work | ops above 0.25 × full |
| I2 | Uniform cap 100 uses at most 0.25 of full work | ops above 0.25 × full |
| I3 | Arity budget 100 gives no more wrong answers than full | wrong above full wrong |
| I4 | Arity budget 100 gives at least full's correct answers minus 2 | correct below full − 2 |
| I5 | Demand-compatible selection gives the same answers and work as full | any answer differs, or work differs by more than 1% |
| I6 | Without the five-parameter definition: at least full's correct, at most full's wrong | either fails |
| I7 | With primitive fallback, cap 100 uses at most 0.85 of full+fallback work and stays within 3 of its correct answers | either fails |

## Developed arms, two independent composed populations (competitor-checked timing is primary)

| # | Claim | Refuted if |
|---|---|---|
| D1 | Witness H/F time ratio below 1.00 on each composed population separately | either at or above 1.00 |
| D2 | Witness H/M time ratio below 1.00, pooled over both | at or above 1.00 |
| D3 | Witness H/R time ratio at or above 1.00, pooled (R stays the economy comparator) | below 1.00 |
| D4 | Paired absolute witness saving H over F is positive on each composed population | any mean at or below 0 |
| D5 | Exact H/F time ratio within 0.95 to 1.05 on each population | outside |
| D6 | Witness H correct answers at least F's, minus 1 per 192, pooled | below |
| D7 | Witness overhead over first preference is at most 0.5 ms per composed task on each population | above 0.5 ms on either |
| D8 | On B `7360101`, witness H/F ratio within 0.95 to 1.05 | outside |

First-preference timing is reported as a separate comparison and is not used to decide D1–D8.

## Provenance and retention, on the fresh stream (`forge grow`, dev histories)

| # | Claim | Refuted if |
|---|---|---|
| P1 | At the last episode, the preferred learner has learned at least 10 wrong programs; the identified-only learner has learned none | preferred below 10, or identified above 0 |
| P2 | The competitor-unrefuted learner has learned at most 2 wrong programs in every episode | any episode above 2 |
| P3 | At n = 192, union retention answers at least as many correctly as each kept learner | either kept learner higher |
| P4 | Revising on each new history alone loses on average at least 10 previously correct answers per episode | average below 10 |
| P5 | At the last episode, the supplied learner's correct answers are within 15 of the preferred learner's | difference above 15 |

## Not claimed

No claim that hierarchy improves candidate discovery beyond the flat containment closure, no universal arity cap,
no claim about environment C, and no claim that greater acquisition depth helps (Pass III is not run).
