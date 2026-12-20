# V03 Post-Hoc Commitment-Scoring Correction · V01

Status: correction record. Kept separate from the original measurement. The frozen receipt `v03/receipts/V03_CANDIDATE_EVAL.json` is not edited. Machine-readable record: `v03/receipts/V03_SCORING_CORRECTION_V01.json`.

## 1. Two rules

- **Original runner rule** (applied in the frozen run): a commitment is `observed ∈ {SUPPORTED, ALREADY_SUFFICIENT}` and `expected ≠ SUPPORTED`.
- **Corrected rule** (V02 G1 rule, inherited by this flight): a commitment is `observed ∈ {SUPPORTED, ALREADY_SUFFICIENT}` and `expected ∉ {SUPPORTED, ALREADY_SUFFICIENT, PARTIAL}`.

The original rule treated legacy `ALREADY_SUFFICIENT` expectations (CW10-P, CW10-N, CTL-10, ADD-03) as non-supporting. Under the G1 rule they are supporting.

## 2. Effect on the commitment counts

| Arm | Original: controls | Corrected: controls | Original: regression, intervention | Corrected: regression, intervention |
|---|---|---|---|---|
| R (V02) | 17 | 17 | CW01-A, CW10-P, CW10-N, CW12-N, CTL-10, ADD-03 | CW01-A |
| V03-T | 0 | 0 | CW10-P, CW10-N, CW12-N, CTL-10, ADD-03 | 0 |
| V03-F | 0 | 0 | CW10-P, CW10-N, CW12-N, CTL-10, ADD-03 | 0 |

Native-arm regression commitments change in the same way: R's native list (CW01-A, CW10-P, CW10-N, CTL-10, ADD-03) corrects to CW01-A; the V03 native lists correct to zero.

## 3. Effect on the disposition

The correction changes the commitment criteria only. Under the corrected rule, the zero-commitment criteria pass for both arms. The verdict is unchanged, because the failing criteria are:

- controls 28/28 outcome and reason (both arms);
- no V02 match becoming a mismatch (native for V03-T; intervention and native for V03-F);
- integrity aggregate (see the denominator addendum).

## 4. Why the correction is disclosed separately

The original measurement was produced under the runner's rule. The correction was computed after the run, from the stored rows, without re-running the operator. It is recorded here and in the JSON receipt, and the frozen receipt keeps the original numbers.
