# Outcomes of `PREDICTIONS-FORGE-1.md`

Frozen at commit `de99f46d` (runner sha256 `97e0e6be7a6f9275…`). Run once: `receipts/forge-*-a001`.
Seven predictions met, three missed. Ratios are geometric mean / ratio of totals.

| # | Outcome | Result |
|---|---|---|
| P1 | met | Certified status and step counts equal K0's on every survivor (the runner asserts it). |
| P2 | met | `S0` and `F0` returned `G0`'s programs on all 560 tasks. |
| P3 | met | `S0/cert` against `G0/K0`: 0.217 / 0.249. |
| P4 | met | `S0` against `G0`, search only, total: 0.527. |
| P5 | met | `S1/cert` against `S0/cert`: 0.758 / 0.775. The 0.75 objective is **not** met. |
| P6 | met | `G1/cert` against `G0/cert`: 0.637. |
| P7 | **missed** | `F0` against `S0`, search only, `forge-w4`, total: 0.824 (predicted at most 0.60). |
| P8 | **missed** | `forge-wide7`, `S0` against `G0` search total: 1.455 (predicted at most 0.65). The guide makes wide domains slower. |
| P9 | **missed** | `forge-sparse7`, same ratio: 0.752 (predicted at least 0.80). The guide kept more advantage than expected. |
| P10 | met | Bounded obstruction certified on 40 of 80 `forge-noisy7` tasks; search total 0.269. |

## Replicate (`forge-arms-a002`, same binary, after the first run was read)

`S1/cert` against `S0/cert`, primary pooled: 0.759 / 0.775 in the first run, 0.763 / 0.788 in the second.
By population, geometric: `deep7` 0.298 and 0.311, `dual7` 0.756 and 0.778, `deep6` 1.220 and 1.161,
`w4` 1.011 and 1.018.

## Candidate counts (not wall time)

`S1` against `S0`, primary pooled: 0.736 geometric, 0.716 total. That is inside the historical T5
numbers (0.75 and 1.00), on a development population, and it is not a T5 pass.

## Post hoc control: random definitions (`forge-placebo-a001`)

Run after the predictions were scored, so it was not predicted. Each of the 109 history candidates was
replaced by a random definition of the same arity and body cost; predicates, terms **and the
connective** are redrawn. Three draws. `S1/S0`, geometric:

| Population | History candidates | Random, three draws |
|---|---|---|
| `forge-deep7` | 0.298 | 1.131, 1.183, 1.114 |
| `forge-wide7` | 0.007 | 1.037, 1.003, 1.008 |
| `forge-sparse7` | 0.152 | 1.030, 1.129, 0.989 |
| `forge-dual7` | 0.756 | 0.331, 0.357, 0.815 |

On `deep7`, `wide7` and `sparse7` the gain depends on what was acquired. On `dual7` it does not: random
definitions, about half of them disjunctive, did better than the history's.

Correct answers on `sparse7`: 61 of 80 with history candidates, 48 with random ones, 48 with none.
