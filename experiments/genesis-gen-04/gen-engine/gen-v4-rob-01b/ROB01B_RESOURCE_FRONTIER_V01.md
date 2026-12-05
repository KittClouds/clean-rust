# ROB-01B Resource Frontier v01 (audit)

Source: `raw/rob01b/resource_audit.json`. Costs are modeled acquisition counts: source bytes of whole passages read, passage regions read, and lookups.
They are not physical runtime measurements, and this flight makes no latency claim.

## Frontier of correct commitments against cost (audit, all 151 decisions)

| Route | Budget | Correct commitments | Mean bytes | Mean regions | Truncated decisions | Non-dominated? |
|---|---|---:|---:|---:|---:|---|
| U | any | 0 | 0 | 0 | — | dominated |
| P (diagnostic) | low | 11 (14 unsupported) | 98.9 | 0.84 | 15 | dominated on precision |
| V1 | low | 0 | 98.9 | 0.84 | 142 | dominated |
| V1 | medium | 25 (0 unsupported) | 181.9 | 1.88 | 0 | yes (cheapest correct route) |
| V2 | medium | 54 (12 unsupported) | 185.1 | 1.88 | 18 | dominated by V3 |
| V3 | medium | 58 (0 unsupported) | 185.1 | 1.88 | 18 | yes |
| V3 | high | 64 (0 unsupported) | 195.3 | 2.12 | 0 | yes (highest correct yield) |

Non-dominated, requiring zero unsupported commitments: V1 medium, V3 medium, V3 high.

## Reading

- The budget cliff is between low (one region) and medium (two regions). With one region, no route can read the candidate passage and the
  specification passage together, so the truncation policy withholds every commitment. V3 at low therefore has zero yield and zero error.
- Medium budget is sufficient for grammar and relation decisions that live in one or two passages. It is insufficient for the four-region F12 plans.
- Going from medium to high adds 6 correct commitments (F12) at 10 more bytes per decision on average. No unsupported commitment is added.
- V2 at medium costs the same as V3 at medium but commits 12 unsupported same-identity judgments. V3's temporal validity check removes them at no added byte cost.

## Caveats

- The byte costs are the sizes of this controlled instrument's passages (roughly 100–250 bytes). Realistic passages would be larger, and the budget tiers would need to be recalibrated.
- Lookup counts are recorded only for decisions that reach the planning step.
- No physical measurement was made.
