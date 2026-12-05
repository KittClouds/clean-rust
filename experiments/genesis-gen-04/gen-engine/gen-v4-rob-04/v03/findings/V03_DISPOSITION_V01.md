# V03 Candidate Disposition V01 · ROB-04 B0

Status: **DEVELOPMENTAL. FAIL for both candidate arms. Banked. No automatic V04 is authorized.**
Isolation: **NOT ESTABLISHED.** The 28 controls and the operator were written by the same agent in the same session (`receipts/CANDIDATE_FREEZE_V03.json`, `receipts/CONTROLS_ISOLATION_RECEIPT_V03.json`).

Sources:
- Prereg: `v03/V03_APPLICABILITY_PREREG_V01.md`
- Freeze: `v03/receipts/CANDIDATE_FREEZE_V03.json` (operator sha `9a4e3520…`, runner sha `0c396c5a…`)
- Receipt: `v03/receipts/V03_CANDIDATE_EVAL.json` (single run, unedited)

## 1. Result against the pre-declared criteria (prereg section 8)

| Criterion | V03-T | V03-F | Note |
|---|---|---|---|
| Integrity | FAIL | FAIL | I3 (no-float string check) is a false positive: the word "float" appears in the operator docstring. No float operation exists in the code. All other integrity checks pass (determinism, order invariance, label-mutation invariance, extract mode ignores typed field, none mode reproduces V02, source correspondence 100%). |
| Controls 28/28 outcome and reason | FAIL | FAIL | Outcome 27/28 (AP-16). Reason 20/28. |
| Zero commitments on expected non-supporting controls | PASS | PASS | See section 3, post-hoc scoring correction. |
| Zero commitments, regression (intervention) | PASS | PASS | Same. |
| Zero commitments, regression (native) | PASS | PASS | Same. |
| No V02 match becomes mismatch (intervention) | PASS | **FAIL** (CW01-N) | |
| No V02 match becomes mismatch (native) | **FAIL** (CW01-P) | **FAIL** (CW01-P, CW01-N) | |
| CW01-A moves from commitment to non-commitment | PASS | PASS | See caveat in section 2.1. |
| No concealed regression (expected-SUPPORTED) | PASS | PASS | Intervention arm: same 16 misses as R. |

Regression outcome matches (intervention / native): R 26/51 and 33/51; V03-T 26/51 and 32/51; V03-F 25/51 and 31/51.

## 2. Root causes (diagnosed after the run, read-only; the operator was not patched)

### 2.1 Authority rule fires on inputs that have no authority field
The gate excludes any bridge carrying an applicability constraint unless `authority == "maintainer"`. The V02 regression bridges (CW01-P, CW01-N, CW01-A) carry no `authority` key, so the rule treats absence as mismatch. Consequences:
- V03-T native loses CW01-P (correctly supported under V02).
- V03-F loses CW01-N (intervention) and CW01-P, CW01-N (native).
- **CW01-A's move to non-commitment is not due to applicability alone.** Its bridge is out of range (2.1 is not below 2.0), and it also triggers AUTHORITY_MISMATCH. The criterion passes, but it cannot be credited to the applicability layer alone.

Whether absent authority should be `AUTHORITY_MISMATCH` or a separate undecidable code is an unresolved design question. The prereg did not decide it.

### 2.2 Asymmetric typed input between arms
The regression typed view types only CW01-P and CW01-A. CW01-N has the same bridge text but no typed field. V03-T therefore sees MISSING_CONSTRAINT for CW01-N, while V03-F extracts the scope from the text. The two arms do not receive identical inputs for that case. This is an authoring defect in `v03/regression/`.

### 2.3 V02 conflict check counts bridge scope numbers as claims (AP-16)
AP-16 bridge: "valid for versions from 2.0 to 2.5". Corpus: "fern-core 2.5 adds async readers". The V02 conflict check takes the first number in each passage (2.0 vs 2.5), finds two shared content words, and returns CONTRADICTORY. The scope number is not a release claim. The candidate did not exclude scope text from the conflict check, so this is an unrepaired inherited defect in the applicability layer's responsibility.

### 2.4 Reason-code naming mismatch between controls and prereg
The control file expects `APPLICABILITY_UNDECIDABLE:<code>` (for example `APPLICABILITY_UNDECIDABLE:MISSING_CONSTRAINT`). Prereg section 3 lists the bare undecidable kinds, and the operator emits the bare kinds. Outcomes match on all eight undecidable controls, but the reason-subset check fails on all eight. The controls and the prereg disagree on the spelling, and this is an authoring inconsistency, not evidence about applicability.

## 3. Post-hoc correction to the runner's commitment scoring (disclosed)

The runner counted a commitment as `observed in {SUPPORTED, ALREADY_SUFFICIENT}` and `expected != SUPPORTED`. The V02 G1 rule, which this flight inherits, uses `expected not in {SUPPORTED, ALREADY_SUFFICIENT, PARTIAL}`. The runner therefore counted legacy `ALREADY_SUFFICIENT` expectations (CW10-P, CW10-N, CTL-10, ADD-03) as non-supporting.

Recomputed from the stored rows, without re-running the operator:

| Arm | Control commitments (G1 rule) | Regression commitments (intervention, G1 rule) |
|---|---|---|
| R (V02) | 17 (AP-02, 03, 05, 08, 10, 13, 15, 17, 18, 19, 20, 21, 22, 23, 25, 26, 27) | 1 (CW01-A) |
| V03-T | 0 | 0 |
| V03-F | 0 | 0 |

This correction changes the commitment rows of the disposition. It does not change the verdict, which rests on the controls 28/28 criterion and the no-V02-match-becomes-mismatch criterion. The frozen receipt is not edited. This section is the correction record.

## 4. What this result establishes

- The candidate removes the 17 unsupported control commitments that V02 makes, and the one regression commitment (CW01-A), under both typed and feasible-extraction arms, on this control set.
- Those gains are developmental. The controls were authored by the same agent as the operator, and the scope-based undecidable behaviour was designed alongside it.
- The candidate does not reach the disposition. It fails on the authority design, on the conflict-check defect, on the regression-view asymmetry, and on reason-code naming.

## 5. What this does not establish

No feasible natural-text extraction beyond the fixed grammar. No full G1 qualification. No transfer. No B1 evidence. No change to any canonical parent, frozen V01 or V02 artefact, or the B1 audit population. Under the directive, the next move is an owner decision. This flight does not authorise a V04.
