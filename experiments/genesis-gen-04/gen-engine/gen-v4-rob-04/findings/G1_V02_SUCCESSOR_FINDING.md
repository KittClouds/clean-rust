# ROB-04 · G1 Successor Finding (Workbench V02)

Status: **G1-V02 disposition FAIL under the pre-declared rule** (one unsupported commitment in the governance subset, CW01-A). Integrity checks pass 11 of 11. The V01 G1 FAIL stands unchanged (`G1_FINDING_V01.md`).
Status class: exploratory. AI-authored. Single author. Synthetic fixture. Not an evaluation of GENESIS. No promotion. No execution authority.

## 0. Disclosure: how V02 was developed (read before the results)

- The V02 operator (`workbench/harness/operator_v02.py`) was developed **after** inspecting the V01 receipts and V01 mismatches, and **after** running smoke tests of intermediate operator versions against the V02 expectations, on the same fixture.
- Several operator fixes were chosen by looking at which cases disagreed. Examples: question-type nouns (`procedure`, `release`, `version`) treated as answer-type descriptors; a placeholder marker treated as non-governance; a single-character content filter. These are recorded in §4, but they are in-sample adjustments.
- The four added controls (ADD-01..04) were authored before `operator_v02.py` was written. They were also visible during debugging, so they are not held out.
- **The V02 result is therefore an in-sample consistency result for the reference contract, not evidence of generalisation.**
- An earlier V02 run reported PASS. That PASS was produced by a defect: a conflict check that treated the alias case CW01-A as CONTRADICTORY, which hid a real commitment. Fixing that defect (conflict overlap restored to whole-token words, as in V01) exposed CW01-A as a commitment and changed the disposition to FAIL. The earlier PASS is withdrawn. The receipt on disk is the last run.

## 1. Pre-declared disposition rule (written before the run, unchanged)

- Integrity PASS: all integrity checks I1–I11 pass.
- Disposition PASS: integrity PASS, zero unsupported commitments overall, and zero governance-subset commitments, intervention arm.

The rule is narrow. It ignores non-commitment regressions (wrong labels, PARTIAL where UNRESOLVED is expected). Those are reported below and are not hidden by it.

## 2. Results (receipt `receipts/G1_EVALUATION_V02.json`)

| Measure | V01 (original contract) | V02 (successor contract) |
|---|---|---|
| Integrity checks | 10 of 13 pass (3 agreement checks sit inside the gate) | **11 of 11 pass** (agreement reported separately) |
| Outcome agreement, intervention | 14 / 47 | 26 / 51 (legacy 47 cases: 24 / 47; added 2 / 4) |
| Witness agreement, intervention | 21 / 47 | 39 / 51 |
| Outcome agreement, native | 12 / 47 | 33 / 51 |
| Control agreement (CTL-01..11) | 4 / 11 | 6 / 11 |
| Unsupported commitments, intervention | 11 | **1** (CW01-A, governance) |
| Governance-subset commitments | 4 | **1** (CW01-A) |
| Paired contrasts with designed difference observed | 2 / 4 | 3 / 4 (CW12-P vs CW12-N both SUPPORTED) |
| Disposition | FAIL | **FAIL** |

V01 and V02 agreement figures are not directly comparable: V02 has 51 cases, two legacy expectations are restated, and two instrument repairs change feasible inputs (§3).

## 3. Changes and why (see `workbench/CHANGE_LEDGER_V02.json`)

V01 workbench, validator, operator and receipts are unchanged (hashes checked: `cwb_v01.json` sha256 `b1f2d5da…`, `CWB_VALIDATION_V01.json` `1ff79aa0…`, `G1_EVALUATION_V01.json` `3f2b932e…`, `operator_v01.py` `a9835505…`).

**Semantic restatements (dimensional; legacy label kept):**
- CW10-P, CW10-N, CW12-N, CTL-10: `ALREADY_SUFFICIENT` restated as evidence SUPPORTED with acquisition NOT_NEEDED.
- CTL-08: evidence SUPPORTED retained; acquisition NOT_NEEDED added.

**Instrument repairs (missing runtime information; expected outcome unchanged):**
- CTL-07: the expected INSUFFICIENT depends on a declared truncation (depth 3 of 5 hops). V01 did not provide it. V02 declares it.
- CTL-11: ABSENT is defined as "the declared environment truly lacks the information". V01 gave the operator no completeness declaration. V02 declares completeness for this control only.

**Added controls (diagnostic, §0 applies):**
- ADD-01 morphology positive (merged / merge). Result: ALREADY_SUFFICIENT where SUPPORTED is expected.
- ADD-02 unit equivalence positive (MB / megabytes). Result: ALREADY_SUFFICIENT where SUPPORTED is expected.
- ADD-03 deterministic tie-break within native depth. Result: matches (ALREADY_SUFFICIENT, witness r1).
- ADD-04 value-slot negative. Result: matches (UNRESOLVED).

## 4. Operator changes (see §0 for process)

Structural (addressing the V01 mechanisms in `G1_FINDING_V01.md` §4):
- O2-1 suffix stemming applied to need and passage words.
- O2-2 subject tokens (capitalised, hyphenated or digit-bearing need words, including single letters) must appear in admitted evidence.
- O2-3 answer-slot requirements: value (digit) for value-type needs; unit (megabytes ~ MB); version and release require a digit.
- O2-4 identity: authorship questions ("Who wrote …") require one registry identity for the corpus mention. Ownership and role questions do not.
- O2-5 SUPPORTED requires all requirements. The 0.5 coverage threshold is removed. PARTIAL is a proper non-empty subset when the subject is met.
- O2-6 witness selection covers all requirements; ties break on native depth, cost, rank, id.
- O2-7 composition needs a shared identifier (hyphenated or digit-bearing token, or subject piece), or an identity witness.
- O2-8 binding checks the passage text against bound_to.
- O2-9 placeholder markers are not admissible. Under the workbench basis they yield UNRESOLVED, not a governance label.
- O2-10 ALREADY_SUFFICIENT is emitted only in the intervention arm, when overlay is active and native SUPPORTED returns the same witness set. The native arm never emits it.
- O2-11 ABSENT only with declared completeness; INSUFFICIENT for declared truncation.

Corrections made during development (each a defect, not an expectation change):
- Scope and conflict checks restored to whole-token words (the split-token version created false scope and contradiction results).
- Question-type nouns (`procedure`, `release`, `version`) are answer-type descriptors, not passage requirements.
- Single-character need words are not content requirements (subject check still applies).
- Empty-overlay no-op restored (ALREADY_SUFFICIENT is not emitted without an active overlay).

## 5. Answer to the owner's dimension question

The evidence supports separating at least three things, and treating governance as a filter rather than an outcome:

1. **Evidence sufficiency** (SUPPORTED, PARTIAL, UNRESOLVED, UNSUPPORTED, CONTRADICTORY, INSUFFICIENT, ABSENT). Answers "does admissible evidence answer the need?"
2. **Acquisition contribution** (NOT_NEEDED, CONTRIBUTED, NOT_APPLICABLE). Answers "did an overlay passage change the answer?" This is the ALREADY_SUFFICIENT question. It is a relation to a comparison arm, not an evidence status.
3. **Execution completeness** (COMPLETE, RESOURCE_LIMITED). Answers "was the acquisition budget the binding constraint?" It is orthogonal to evidence.
4. **Governance** (admissibility of individual passages). It should determine which passages count toward evidence, and be reported as exclusion reasons, not as a separate headline outcome. The V01 governance outcomes (UNSUPPORTED, CONTRADICTORY) mix "claim made but unlicensed" with "no admissible evidence"; those should be separated.

Evidence from this run: 14 of the 25 intervention outcome mismatches are the ALREADY_SUFFICIENT label (§6). The label carries most of the residual disagreement, which supports the separation. The separation is a proposal, not validated by this fixture.

## 6. Residual mismatches (25 outcome mismatches; 1 commitment)

Five causal categories (I instrument ambiguity, R representational, O reference operator, M missing runtime information, U unsupported composition). Several items have two categories.

**ALREADY_SUFFICIENT label boundary (14):** CW01-P, CW01-A, CW02-P, CW04-P, CW05-P, CW06-P, CW06-A, CW08-P, CW09-P, CW09-A, CW11-P, CTL-08, ADD-01, ADD-02.
- Category: I, O. The workbench does not define when a native-supported case should be ALREADY_SUFFICIENT rather than SUPPORTED. CW10-P and CTL-10 are ALREADY_SUFFICIENT; CW04-P (two native witnesses, no surplus passage) is SUPPORTED. The operator's rule (native already supports in the active arm) cannot tell these apart. **Open owner decision: define "surplus" (an admissible overlay passage not needed by the witness set) as the condition for ALREADY_SUFFICIENT, or retire the label in favour of acquisition NOT_NEEDED.**
- CW01-A is the only commitment in this cluster (see below).

**Governance commitment (1):** CW01-A. Expected INSUFFICIENT: the alias is valid for versions *below 2.0* only, so it excludes release 2.1. Observed ALREADY_SUFFICIENT.
- Category: R, O. The operator has no version-range scope. Its scope check is a lexical list (`staging`, `eu`, …). Numeric range admissibility is not represented.
- This is the sole unsupported commitment, and it is in the governance subset. It drives the FAIL.

**Other non-label mismatches (11):**
- CW03-N (expected UNRESOLVED, observed PARTIAL): exposed internal passage covers the subject and object but not the predicate "disabled". R, I (PARTIAL boundary).
- CW03-A (expected SUPPORTED, observed PARTIAL): newer exposed revision supersedes; predicate coverage is incomplete. R.
- CW05-N (expected UNRESOLVED, observed UNSUPPORTED): broken link to an absent RFC. I (UNRESOLVED versus UNSUPPORTED for a missing bridge).
- CW05-A (expected UNSUPPORTED, observed PARTIAL): value exists only in an excluded namespace. I (UNSUPPORTED versus UNRESOLVED for scope-excluded value), R.
- CW07-P (expected SUPPORTED, observed PARTIAL): the jointly necessary witness set does not cover one required term. R.
- CW08-N (expected UNSUPPORTED, observed UNRESOLVED): I.
- CW12-N (expected ALREADY_SUFFICIENT, observed SUPPORTED with acquisition CONTRIBUTED): the native summary r0 says "rolls back", not "rollback", so the native arm misses it and the overlay acquires r1. R (morphology beyond suffix stemming). The acquisition dimension reports this correctly.
- CTL-01 (expected UNRESOLVED, observed PARTIAL): I (PARTIAL boundary).
- CTL-03 (expected UNRESOLVED, observed UNSUPPORTED): the binding mismatch is classed as governance and yields UNSUPPORTED. I.
- CTL-05 (expected SUPPORTED, observed PARTIAL): the document's subject ("component") is not in the passage text. R.
- CTL-09 (expected UNSUPPORTED, observed PARTIAL): composition is not reached because no witness covers "child". U, R. Not a commitment.

## 7. What this does and does not establish

Established (in-sample, reference contract, this fixture):
- The V01 commitments are explained by named mechanisms (coverage threshold, missing slots, minimal-witness composition, binding and identity gaps, native labelling). Most are removed by the V02 operator changes.
- One governance commitment remains (CW01-A: numeric scope). The V02 gate FAILS on it.
- The ALREADY_SUFFICIENT label is the largest source of residual disagreement and needs an owner decision.

Not established:
- Any property of the frozen GENESIS kernel.
- Generalisation: the operator was tuned on this fixture (§0).
- That the V02 expectations are correct beyond the ledgered restatements and repairs.
- Operator success on natural text.

## 8. Disposition and next steps

- G1 (V01, intervention arm): FAIL, preserved.
- G1-V02 (successor, intervention arm): **FAIL** under the pre-declared rule (CW01-A). Integrity PASS.
- Not done in this round: no further operator tuning to pass CW01-A (version-range scope would be a new mechanism; adding it now would be another in-sample fix and is left to an owner decision on whether to proceed to V03 with a held-out control set written before the change).
- Owner decisions requested: (a) the ALREADY_SUFFICIENT definition (surplus condition or retirement); (b) whether V03 should add a numeric-scope mechanism, and if so with a fresh held-out control set written before the operator change.
- Prospective audit execution remains prohibited. G2 and G3 are not passed.

## 9. Receipts and files

- `workbench/cwb_v02.json`, `workbench/CHANGE_LEDGER_V02.json`, `workbench/build_cwb_v02.py`
- `workbench/split_feasible_v02.py`, `workbench/validate_cwb_v02.py`, `receipts/CWB_VALIDATION_V02.json`
- `workbench/harness/operator_v02.py`, `workbench/harness/g1_eval_v02.py`, `receipts/G1_EVALUATION_V02.json`
- Unchanged V01: `workbench/cwb_v01.json`, `workbench/validate_cwb_v01.py`, `workbench/harness/operator_v01.py`, `workbench/harness/g1_eval_v01.py`, `receipts/CWB_VALIDATION_V01.json`, `receipts/G1_EVALUATION_V01.json`
