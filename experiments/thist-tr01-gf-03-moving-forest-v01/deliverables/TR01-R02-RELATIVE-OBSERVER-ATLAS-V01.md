# TR01-R02-RELATIVE-OBSERVER-ATLAS-V01 · Observers on reconstructed families

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: measured on reconstructed fixtures; the scientist's archive was not admitted. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


## Pass criterion (declared, unchanged)
Relative error ≤ 10⁻⁶ against the exact rational reference. Refused and non-finite results are reported separately and are not passes.

## Observers
O2 direct relative FP64; O3 p-chart compiled relative; O3R rapidity compiled relative (scaled norm); O3Rn rapidity compiled relative with the naive norm (control); O3Ru uncompiled rapidity (control); O4 fixed-axis light-cone (collinear only).

## Results by group (v2 exact reference, 42 fixtures)
| group | O2 | O3 | O3R | O3Rn | O3Ru | O4 |
|---|---|---|---|---|---|---|
| CL-q0.5 | 6 ok / 0 pass / 2 non-finite / 0 refused | 8 ok / 1 pass / 0 non-finite / 0 refused | 8 ok / 8 pass / 0 non-finite / 0 refused | 8 ok / 8 pass / 0 non-finite / 0 refused | 7 ok / 0 pass / 1 non-finite / 0 refused | 8 ok / 8 pass / 0 non-finite / 0 refused |
| CL-q0.9 | 3 ok / 0 pass / 1 non-finite / 0 refused | 4 ok / 0 pass / 0 non-finite / 0 refused | 4 ok / 4 pass / 0 non-finite / 0 refused | 4 ok / 4 pass / 0 non-finite / 0 refused | 2 ok / 0 pass / 2 non-finite / 0 refused | 3 ok / 3 pass / 1 non-finite / 0 refused |
| NC-q0.5 | 0 ok / 0 pass / 1 non-finite / 0 refused | 0 ok / 0 pass / 1 non-finite / 0 refused | 0 ok / 0 pass / 0 non-finite / 1 refused | 0 ok / 0 pass / 0 non-finite / 1 refused | 0 ok / 0 pass / 1 non-finite / 0 refused | 0 ok / 0 pass / 1 non-finite / 0 refused |
| NC-q0.9 | 1 ok / 1 pass / 4 non-finite / 0 refused | 1 ok / 1 pass / 4 non-finite / 0 refused | 3 ok / 3 pass / 0 non-finite / 2 refused | 1 ok / 1 pass / 2 non-finite / 2 refused | 3 ok / 3 pass / 2 non-finite / 0 refused | 1 ok / 1 pass / 4 non-finite / 0 refused |
| TC-8 | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 0 ok / 0 pass / 0 non-finite / 1 refused |
| TC-32 | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 0 ok / 0 pass / 0 non-finite / 1 refused |
| TC-128 | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 1 ok / 1 pass / 0 non-finite / 0 refused | 0 ok / 0 pass / 0 non-finite / 1 refused |
| SP-0 | 3 ok / 3 pass / 0 non-finite / 0 refused | 3 ok / 3 pass / 0 non-finite / 0 refused | 3 ok / 3 pass / 0 non-finite / 0 refused | 3 ok / 3 pass / 0 non-finite / 0 refused | 3 ok / 3 pass / 0 non-finite / 0 refused | 0 ok / 0 pass / 0 non-finite / 3 refused |
| SP-128 | 3 ok / 3 pass / 0 non-finite / 0 refused | 3 ok / 3 pass / 0 non-finite / 0 refused | 3 ok / 3 pass / 0 non-finite / 0 refused | 3 ok / 3 pass / 0 non-finite / 0 refused | 3 ok / 3 pass / 0 non-finite / 0 refused | 0 ok / 0 pass / 0 non-finite / 3 refused |

Cell format: ok / pass / non-finite / refused (counts). Full maxima are in `results/rapidity-atlas-v2-summary.json`.

## v1 reconstruction (checkpoint atlas, 200-digit mpmath truth)
Retained for the record. The checkpoint's TC family was corrected after its first run (a non-orthogonal rotation was used); the corrected v1 results are in `results/observer-atlas-summary.json`, which the v2 table supersedes for the collinear families (agreement to the printed precision was checked against `results/fixtures-v2.json`).

## Shared prefix
All observers pass on the shared-prefix family (3 ok / 3 pass / 0 non-finite / 0 refused for O3R at depth 128). The scientist's global-FP64 failure (213.489 at depth 64) is **not reproduced**: our shared-prefix family uses small boosts.

## Limits
Conclusions apply to the reconstructed fixtures only; no superiority of any observer is claimed for other populations.
