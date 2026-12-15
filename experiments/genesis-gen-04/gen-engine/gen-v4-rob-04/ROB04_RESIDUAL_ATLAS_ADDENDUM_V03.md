# ROB-04 Residual Atlas Addendum V03 · Computational residual responsibilities

Status: addendum to `ROB04_HISTORICAL_INVENTORY_AND_RESIDUAL_ATLAS_V01.md`. Does not edit that file. Exploratory, AI-only, developmental. Not human-adjudicated. No corrective successor is authorised. The atlas entries below are **responsibilities that remain unmet**, not causal claims about the native GENESIS kernel.

Source of observations: `v03/findings/V03_DISPOSITION_V01.md` and `v03/receipts/V03_CANDIDATE_EVAL.json` (single frozen run, FAIL for both arms, banked).

Dimensions: I (information availability), F (functional limitation), B (native boundary), G (governance), C (cost). Multi-label.

## Atlas entries (V03 residuals)

| Atlas entry | Dimension | Residual responsibility | Observed in V03 | Evidence | Status |
|---|---|---|---|---|---|
| V03-R1 | F | **Typed applicability and version ordering.** A bridge's validity range must be compared as an ordered version domain (integer tuples, trailing-zero stripped), with undecidable kinds (missing, ambiguous, out-of-domain, invalid) carried as explicit codes. | Controls: 27/28 outcome match (V03-T and V03-F). Failures: AP-16 (below) and the reason-code naming issue (V03-R4). Regression: CW01-A moves to non-commitment. | `V03_DISPOSITION_V01.md` §1 | Partly met on this control set. Developmental. |
| V03-R2 | G | **Missing authority versus incompatible authority.** An absent `authority` field is not the same as an authority that is not `maintainer`. The operator collapsed both into AUTHORITY_MISMATCH. | Losses of previously correct V02 behaviour (CW01-P native under V03-T; CW01-N intervention under V03-F). | `V03_DISPOSITION_V01.md` §2.1 | Open. The prereg did not decide the rule. |
| V03-R3 | F (semantic role) | **Applicability bounds versus asserted values.** A number inside a scope phrase ("valid for versions from 2.0 to 2.5") is a bound, not a release claim. The V02 conflict check treats it as an asserted value. | AP-16 returned CONTRADICTORY (expected SUPPORTED) on both arms. | AP-16 control; `V03_DISPOSITION_V01.md` §2.3 | **Recorded as a semantic-role representation failure.** Open. |
| V03-R4 | G (contract) | **Reason-code contract inconsistency.** The controls expect `APPLICABILITY_UNDECIDABLE:<code>`. The prereg lists bare `<code>`. The operator emits bare codes. | 8 of 8 undecidable controls fail the reason check with correct outcomes. | `V03_DISPOSITION_V01.md` §2.4 | Open. Authoring inconsistency. |
| V03-R5 | I | **Typed observation availability and arm asymmetry.** When one arm has typed fields for a bridge and the other arm must extract them from text, the two arms do not see the same input. | CW01-N: typed field absent in the regression view. V03-T returns MISSING_CONSTRAINT; V03-F extracts the scope. | `V03_DISPOSITION_V01.md` §2.2 | Open. Authoring defect in the regression view. |
| V03-R6 | G | **Preservation of previously correct behaviour under governance interventions.** A governance rule added to fix one failure must not remove a correct V02 result on a case it was not designed for. | CW01-P (native), CW01-N (intervention, V03-F). Both were V02 SUPPORTED or correct before the intervention. | V03 regression rows | Open. Criterion 4 of the disposition failed. |

## Specific case records

**AP-16 · semantic-role representation failure (V03-R3).** The control's bridge scope "from 2.0 to 2.5" and the corpus's "fern-core 2.5 adds async readers" describe the same release. The V02 conflict check reads "2.0" from the bridge as an asserted value that contradicts "2.5" from the corpus, and returns CONTRADICTORY. The scope bound is in a different semantic role from an asserted release, and the representation does not separate them.

**CW01-A · confounded exclusion (V03-R2 and applicability).** The CW01-A bridge ("valid for versions below 2.0 only", release 2.1) is excluded by two rules at once: applicability (2.1 is not below 2.0, APPLICABILITY_OUT_OF_RANGE) and authority (no `authority` field, AUTHORITY_MISMATCH). The move from commitment to non-commitment is therefore **not attributable to the applicability layer alone**. This confounding is preserved. It is not resolved here and must not be cited as a clean applicability result.

## What this addendum does not do

- It does not authorise a corrective successor, a V04, or any new candidate.
- It does not establish that any residual is a property of the native GENESIS kernel. The operator is a same-author lexical contract, and the controls are same-author.
- It does not change the status of A-01 to A-13 in the V01 atlas.
- It does not claim independent applicability qualification, general extraction capability, or causal isolation of the numerical applicability mechanism.
