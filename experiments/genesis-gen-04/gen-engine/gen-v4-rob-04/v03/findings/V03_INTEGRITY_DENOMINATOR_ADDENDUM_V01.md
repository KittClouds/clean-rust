# V03 Integrity-Check Denominator Reconciliation · Addendum V01

Status: documentary addendum. The frozen receipt `v03/receipts/V03_CANDIDATE_EVAL.json` is **not** modified. The aggregate integrity result recorded there (FAIL) stands. This addendum reconciles what the denominator is and where each check comes from.

Frozen receipt sha256: recorded in `v03/receipts/V03_SCORING_CORRECTION_V01.json` (field `frozen_receipt_sha256`).

## 1. Denominator

The frozen receipt enumerates **ten** integrity checks, I1 through I10. No eleventh check exists in the receipt, the runner, or the freeze receipt. Result as recorded: 9 pass, 1 fails (I3).

## 2. Provenance of each check

Sources: `v03/V03_APPLICABILITY_PREREG_V01.md` (the declared contract), and `v03/receipts/CANDIDATE_FREEZE_V03.json`.

| Check | What it tests | Where it is declared |
|---|---|---|
| I1 no evaluator fields in feasible view | feasible input is clean | Prereg §8 integrity list |
| I2 operator does not read evaluator | operator source has no evaluator reference | **Added by the runner. Not enumerated in the prereg.** Supports §2 "operator never reads" the evaluator split. |
| I3 no float in operator | no floating-point comparison | Prereg §3 ("No floating-point comparison anywhere") |
| I4 regression typed fields match text | typed view is authored against the V02 text | Prereg §6 ("recorded as an authored input and checked against their text") |
| I5 source correspondence | V03-F extraction equals typed field in canonical form | Prereg §5 and §8 |
| I6 none mode reproduces V02 | the gate adds nothing when disabled | **Added by the runner.** Supports prereg §1 scope statement ("does not change ... beyond what V02 already does"). Not enumerated in §8. |
| I7 determinism | identical reruns | Prereg §6 and §8 |
| I8 order invariance | results independent of case order | Prereg §6 and §8 |
| I9 label-mutation invariance | results independent of evaluator labels | Prereg §6 and §8 |
| I10 extract mode ignores typed field | V03-F reads only the scope text | Prereg §2 ("It ignores applicability_typed") |

## 3. What is declared and what was added

- **Declared in the prereg, required by §8:** I1, I5, I7, I8, I9. All five pass.
- **Declared in the prereg, outside the §8 list:** I3 (§3 float rule), I4 (§6 authored-input check), I10 (§2 arm definition). I3 fails, I4 and I10 pass.
- **Added by the runner, not enumerated in the prereg:** I2 and I6. Both pass.

On the prereg-declared set (I1, I3, I4, I5, I7, I8, I9, I10), the result is 7 pass and 1 fail. The failing check is I3.

## 4. Status of I3

I3 failed because its regular expression matched the word "float" in the operator's docstring ("No float is produced or compared anywhere"). The operator's code contains no float operation; a grep for `float(` in `v03/operator_v03.py` returns nothing. I3 is therefore a **check-implementation false positive**. It is recorded as a failure, not reclassified as a pass, because the frozen receipt is not edited and the failing result was reached under the pre-declared run.

Honest reading: the integrity aggregate FAIL is partly caused by a defective string check. The substantive V03 dispositions (section 4 of `V03_DISPOSITION_V01.md`) rest on the controls and regression criteria, which do not depend on I3.

## 5. What this reconciliation does not change

- The frozen receipt keeps its I1–I10 record and its FAIL aggregate.
- No check was re-run, rewritten, or added to the frozen run.
- The two checks added by the runner (I2, I6) are disclosed here as extras. They do not change the aggregate.
