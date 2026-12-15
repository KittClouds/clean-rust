# Transformation Consistency Atlas

For each complete family, the base MATCH prediction is mapped into SWAP, MISMATCH_CTX, and MISMATCH_ENT siblings using source construction identity fields. The map is partial when a predicted entity has no valid counterpart in the sibling. A family-level exact result is not treated as proof of equivariance.

| Seed | Reader | Correct and equivariant edges | All scored edges | Equivariant edges, including incorrect |
|---|---|---:|---:|---:|
| 20261202 | R4 | 192/360 (53.33%) | 360 | 241/360 (66.94%) |
| 20261202 | Top1 | 144/360 (40.00%) | 360 | 268/360 (74.44%) |
| 20261202 | C | 173/360 (48.06%) | 360 | 205/360 (56.94%) |
| 20261202 | D | 181/360 (50.28%) | 360 | 221/360 (61.39%) |
| 20261202 | E0 | 235/360 (65.28%) | 360 | 256/360 (71.11%) |
| 20261202 | E1 | 185/360 (51.39%) | 360 | 213/360 (59.17%) |
| 20261202 | E2 | 200/360 (55.56%) | 360 | 214/360 (59.44%) |
| 20261202 | E3 | 200/360 (55.56%) | 360 | 214/360 (59.44%) |
| 20261203 | R4 | 195/360 (54.17%) | 360 | 240/360 (66.67%) |
| 20261203 | Top1 | 144/360 (40.00%) | 360 | 268/360 (74.44%) |
| 20261203 | C | 179/360 (49.72%) | 360 | 206/360 (57.22%) |
| 20261203 | D | 175/360 (48.61%) | 360 | 214/360 (59.44%) |
| 20261203 | E0 | 235/360 (65.28%) | 360 | 258/360 (71.67%) |
| 20261203 | E1 | 187/360 (51.94%) | 360 | 227/360 (63.06%) |
| 20261203 | E2 | 192/360 (53.33%) | 360 | 205/360 (56.94%) |
| 20261203 | E3 | 192/360 (53.33%) | 360 | 205/360 (56.94%) |

Each seed contributes 120 complete families × 3 mapped sibling edges. Unscorable partial mappings remain in the 360-edge denominator and are itemized in the JSON analysis. Candidate-order equivariance of the E2/E3 orientation score is a separate algebraic test; it does not establish language transformation invariance.

## Correctness × transformation classification

For each seed and reader, the three sibling edges per complete family are classified separately. Partial mappings and abstentions are not counted as wrong predictions; they remain explicit in the unscorable column.

| Seed | Reader | Correct & equivariant | Correct, not equivariant | Wrong but equivariant | Wrong & not equivariant | Unscorable |
|---|---|---:|---:|---:|---:|---:|
| 20261202 | R4 | 192 | 0 | 49 | 97 | 22 |
| 20261202 | C | 173 | 0 | 32 | 76 | 79 |
| 20261202 | D | 181 | 0 | 40 | 71 | 68 |
| 20261202 | E0 | 235 | 0 | 21 | 68 | 36 |
| 20261202 | E1 | 185 | 0 | 28 | 75 | 72 |
| 20261202 | E2 | 200 | 0 | 14 | 76 | 70 |
| 20261202 | E3 | 200 | 0 | 14 | 76 | 70 |
| 20261203 | R4 | 195 | 0 | 45 | 98 | 22 |
| 20261203 | C | 179 | 0 | 27 | 81 | 73 |
| 20261203 | D | 175 | 0 | 39 | 80 | 66 |
| 20261203 | E0 | 235 | 0 | 23 | 72 | 30 |
| 20261203 | E1 | 187 | 0 | 40 | 76 | 57 |
| 20261203 | E2 | 192 | 0 | 13 | 79 | 76 |
| 20261203 | E3 | 192 | 0 | 13 | 79 | 76 |

A transformation-consistent error is still an error. Exact correctness under a transformation and behavioral equivariance are separate properties. Candidate-order antisymmetry is an algebraic property and is not included in these language-transformation counts.
