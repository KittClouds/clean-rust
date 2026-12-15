# ROB-01B-N Resource Frontier v01

Modelled acquisition costs only: source bytes of whole passages read, regions visited, and lookups. No physical runtime is measured and no latency claim is made. Source: `raw/rob01bn/transfer_runs.json`.

## Costs by arm and budget (mean per decision, n = 28)

| Arm | Budget | Bytes | Regions | Lookups | Truncated |
|---|---|---:|---:|---:|---:|
| P | medium / high / full | 334 | 1.00 | 0 | 0 |
| V1 | medium / high / full | 334 | 1.00 | 1 | 0 |
| V2, V3, T | low | 55 | 0.43 | 2 | 26 |
| V2, V3, T | medium | 428 | 1.64 | 2 | 17 |
| V2, V3, T | high | 797 | 3.00 | 2 | 14 |
| V2, V3 | full | 1,845 | 8.25 | 2 | 0 |
| T | full | 1,846 | 8.29 | 2 | 0 |

## Comparison with ROB-01B (synthetic)

| Quantity | ROB-01B, V3 high | ROB-01B-N, V3 high | ROB-01B-N, V3 full |
|---|---:|---:|---:|
| Mean bytes | 195 | 797 | 1,845 |
| Mean regions | 2.12 | 3.00 | 8.25 |

At full access, the natural panel needs about 9.4 times the bytes and about 3.9 times the regions per decision compared with the synthetic instrument's high budget. The high budget (4,096 bytes, 4 regions) truncates 14 of 28 natural decisions, against none of the synthetic decisions.

## Reading

- Access cost is real. The natural candidate passages are long, and the identifiers recur across each document.
- The high budget is insufficient for half the panel. Full access is not sufficient for any commitment, so the cost is not what limits the flight.
- Lookups stay at two per decision (one per identifier), so lookup cost does not grow with document size in this panel.
- The budgets were not recalibrated for natural documents. The owner's plan retained them for comparability, and this flight follows that rule.

## Caveats

- Byte costs are for the packet lines the verifier reads. The full document is not read.
- The frontier has no non-dominated point with a commitment, because no arm commits on this panel.
