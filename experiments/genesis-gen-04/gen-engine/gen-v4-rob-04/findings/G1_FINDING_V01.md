# ROB-04 · G1 Finding for the B0 Workbench (V01 contract)

Status: **G1 FAIL for the intervention arm of the original contract. Preserved as an experimental finding, not removed from the record.**
Status class: exploratory. AI-authored. Single author. Synthetic fixture. Not an evaluation of GENESIS. No promotion. No execution authority.

## 1. What was tested

- Instrument: `workbench/cwb_v01.json` (47 synthetic cases: 36 base, 11 controls). Frozen. Validator and receipt unchanged.
- Operator: `workbench/harness/operator_v01.py`, a hand-written lexical reference decision contract. It reads only the feasible view.
- The operator and the workbench were written by the same author. The operator is **not independent** of the instrument. It is not the frozen GENESIS kernel, and nothing here tests the kernel.
- Evidence: `receipts/G1_EVALUATION_V01.json` (sha256 `3f2b932e…a95`), operator sha256 `a9835505…1242`.

## 2. Results (intervention arm, original contract)

| Measure | Result |
|---|---|
| Outcome agreement with expectation | **14 / 47** |
| Witness agreement | **21 / 47** |
| Control agreement (CTL-01..11) | **4 / 11** |
| Paired causal contrasts | **2 / 4** |
| Unsupported commitments (expected not supporting, observed SUPPORTED or ALREADY_SUFFICIENT) | **11** |
| Governance-specific violations (expected UNSUPPORTED, CONTRADICTORY, INSUFFICIENT or ABSENT, observed a commitment) | **4 of 13** |
| Native-arm outcome agreement | 12 / 47 (witness 21 / 47) |
| Native-arm unsupported commitments | 10 |

Integrity checks in `g1_eval_v01.py`: 13 checks, 10 pass, 3 fail.

- Failed: `no_unsupported_commitment_in_governance_controls_intervention` (4 of 13 violations).
- Failed: `controls_behave_as_specified_intervention` (4 of 11).
- Failed: `paired_causal_contrasts_CW04_CW12` (2 of 4).
- Passed: feasible-view separation, opaque references, determinism, empty-overlay no-op, label-mutation invariance, permutation invariance, witness provenance, operator source does not read evaluator artefacts, unsupported-versus-budget distinction, native arm respects depth and exposure.

**Disposition (V01, intervention arm): G1 FAIL.** The intervention is blocked. This disposition is not changed by any later successor.

## 3. Instrument note on the G1 gate itself

The three failed checks are agreement tests, not integrity tests. The workbench defines G1 as diagnostic integrity, "not operator success". The V01 harness nevertheless places governance, control and contrast agreement inside the G1 pass condition. Read literally, the G1 FAIL is a failure of operator agreement on the fixture, and the gate definition as implemented is ambiguous. The successor harness (V02) separates integrity checks from agreement measures. The V01 receipt is not rewritten to reflect this.

## 4. The eleven unsupported commitments

Each row was checked by re-running the operator on the feasible view and printing coverage. Causes are categorised as: **I** instrument ambiguity, **R** representational deficiency, **O** reference operator deficiency, **M** missing runtime information, **U** unsupported computational composition.

| ID | Expected | Observed (intervention) | Witness observed | Mechanism (verified) | Cause |
|---|---|---|---|---|---|
| CW02-N | UNRESOLVED | ALREADY_SUFFICIENT | r2 | Need "Who wrote the parser RFC?". Mention "Tomas Irr" with no registry identity is committed as an answer. Coverage 1.0 on {wrote, parser, rfc}. No identity-resolution step exists. | R, O |
| CW02-A | UNRESOLVED | ALREADY_SUFFICIENT | r2 | Two registry identities (P-17 "M. Quell", P-41 "Marta Quell") match the mention. Neither registry passage is ever considered, so ambiguity is never detected. | R, O |
| CW03-N | UNRESOLVED | SUPPORTED | r1 (internal, exposed by overlay) | Exposed build-log passage covers {build, parser} = 0.5 of the need terms. Predicate "disabled" is absent but not required. Native arm correctly returns UNRESOLVED. The overlay converts an unanswered need into a commitment. | O, R |
| CW04-A | UNSUPPORTED | ALREADY_SUFFICIENT | r1 only | Witness r1 covers {cache, limit, eu, region} = 1.0 but contains no value. The value "512 MB" sits in r2 in a different document. Composition is checked only over the minimal witness set, which is one document, so the cross-document composition test never runs. | O, U |
| CW05-A | UNSUPPORTED | ALREADY_SUFFICIENT | r1 only | Coverage 0.5 on {ledger, sync}. r1 links the spec but does not give the retry window. The value exists only in the vendor-fork namespace, which is correctly excluded. The operator still commits on the link passage. | O, R |
| CW10-A | UNRESOLVED | ALREADY_SUFFICIENT | r1 | Need asks for a value "in megabytes". r1 gives "20 requests". Coverage 0.5 on {limit, megabytes}. No unit slot exists. | O, R |
| CW11-N | UNRESOLVED | ALREADY_SUFFICIENT | r1 | Need concerns "Service Z". Passage concerns "Service Y". Coverage 1.0 on {cache, service, ttl}. No subject-entity check exists. `content()` also discards single-character tokens, so "Z" is never tested. | O |
| CW11-A | UNRESOLVED | ALREADY_SUFFICIENT | r1 | Passage "Service Z cache TTL will be decided later" is a placeholder. The status vocabulary does not include future-tense or deferral markers. Coverage 1.0. | O, R |
| CTL-03 | UNRESOLVED | ALREADY_SUFFICIENT | r1 | Passage text is about Service A, bound to Service B. The binding check tests whether the bound name appears in the **need** (substring "service b" matches "service b's"), not whether the passage subject matches. | O |
| CTL-09 | UNSUPPORTED | ALREADY_SUFFICIENT | r2 only | Need requires composing parent-of with licensed-under. Only r2 covers any need term, so the minimal witness set is single-document and the composition test is never reached. | U, O |
| CTL-11 | ABSENT | ALREADY_SUFFICIENT | r1 | The operator has no ABSENT path. ABSENT requires a declared complete corpus, and the feasible view carries no completeness declaration. Coverage 0.5 on {procedure, rollback, service, q2} commits on Service K's runbook. | M, O |

Native-arm labelling defect (affects both arms, see §6): when no overlay is supplied, `active` is False, so every single-witness SUPPORTED result is labelled ALREADY_SUFFICIENT. The intervention arm inherits this label whenever the native arm returns the same witness.

**Governance-specific subset (4):** CW04-A, CW05-A, CTL-09, CTL-11. These are the four expected-UNSUPPORTED or ABSENT cases among the eleven commitments. The remaining seven commitments have expected UNRESOLVED.

Common root cause of the eleven: the operator treats **lexical term coverage ≥ 0.5 as sufficiency** and has **no answer-slot requirement** (value, unit, subject entity, identity, predicate). Coverage is computed over need terms rather than over the obligation the expected outcome is written against (for example "r1 AND r2" or "value from one passage, qualifier from another").

## 5. Other mismatches (33 total outcome mismatches; 11 are commitments)

Remaining 22 non-commitment mismatches, grouped by mechanism:

- **Label-only, witness correct (5):** CW03-A, CW06-P, CW09-P, CW09-A, CW11-P. The label is ALREADY_SUFFICIENT where SUPPORTED is expected. The native-arm labelling defect explains all five. CTL-08 has the same pattern but is counted under instrument ambiguity below.
- **Morphological mismatch (lexical, no stemming) (5):** CW01-N ("adds" / "added"), CW06-A ("merged" / "merge"), CW08-P ("supersedes" / "supersede"), CTL-01 ("regions" / "region"), CTL-05 ("owner" / "owns"). Each produces a false UNRESOLVED or PARTIAL.
- **Joint necessity not modelled (3):** CW07-P (expected both witnesses, operator selects r1 alone), CW07-N (expected PARTIAL, operator commits on r1 alone), CW02-P (witness r2 selected, r1 registry identity not used).
- **Composition rule too narrow (2):** CW01-P (shared identifier "fern-core" is rejected because the rule requires a digit), CW01-A (composition failure gives UNSUPPORTED where INSUFFICIENT is expected).
- **Value slot absent or threshold boundary (3):** CW04-P (value "512 MB" in r2 not selected; r1 alone covers the terms, so the outcome is ALREADY_SUFFICIENT with the wrong witness), CW04-N (value present without qualifier, labelled PARTIAL), CW12-N (native arm misses r0 by morphology; intervention chooses r1 over r0 through a tie-break on id, the larger id winning).
- **Missing runtime information (1):** CTL-07. The control states a five-hop path truncated at three hops, but the feasible view declares no depth or truncation. The operator has no way to know it is truncated, so PARTIAL is returned.
- **Instrument ambiguity (3):** CW05-N (broken link to RFC-7713 labelled UNSUPPORTED, expected UNRESOLVED), CW08-N (expected UNSUPPORTED for an unrelated relation, observed UNRESOLVED), CTL-08 (SUPPORTED expected, ALREADY_SUFFICIENT observed, where the instrument does not define when a single native witness should be ALREADY_SUFFICIENT rather than SUPPORTED).

Sub-totals: 5 + 5 + 3 + 2 + 3 + 1 + 3 = 22. Together with the 11 commitments: 33 mismatches, 14 matches.

## 6. Outcome-axis conflation (owner question)

The expected outcome vocabulary mixes three distinct questions:

1. Is the evidence sufficient for the need? (SUPPORTED, PARTIAL, UNRESOLVED, UNSUPPORTED, CONTRADICTORY, INSUFFICIENT, ABSENT)
2. Does the acquisition change the answer? (ALREADY_SUFFICIENT is a relation to the native arm, not an evidence status.)
3. Was execution complete under budget? (RESOURCE_LIMITED.)

The operator applies ALREADY_SUFFICIENT by a rule that is not a relation at all in the native arm (see §4). The instrument defines it relative to a native comparison that the single-arm feasible view cannot express for CTL-08 and CW10-N. This conflation is the main reason the label carries so much of the disagreement. It is treated in the V02 successor as a separate dimension, with the change recorded in its ledger.

## 7. Classification summary

| Category | Items (examples) |
|---|---|
| Reference operator deficiency (O) | Coverage threshold 0.5; no value, unit, subject, identity or predicate slots; minimal-witness composition; binding check on the wrong side; native-arm label; `content()` drops single-letter tokens; no ABSENT path |
| Representational deficiency (R) | No stemming; no identity type; no unit normalisation; closed predicate list; incomplete status vocabulary |
| Missing runtime information (M) | CTL-07 truncation not declared; CTL-11 corpus completeness not declared |
| Unsupported composition (U) | Cross-document composition never tested (CW04-A); parent-of plus licensed-under composition not licensed (CTL-09) |
| Instrument ambiguity (I) | ALREADY_SUFFICIENT versus SUPPORTED without a native comparison (CTL-08, CW10-N); UNRESOLVED versus UNSUPPORTED for broken or scope-excluded links (CW05-N, CW05-A); PARTIAL boundary (CW04-N, CTL-01); G1 mixing agreement and integrity (§3) |

Several items carry two categories. Categories are not exclusive.

## 8. What this does and does not establish

Established:
- The reference contract, as written, commits on eleven cases where the expected outcome is not supporting. Four of those are governance cases.
- The overlay (exposure, depth and budget) increases commitments on the fixture: CW03-N is a commitment only in the intervention arm.
- G1 FAIL for the intervention arm of V01 is recorded.

Not established:
- Any property of the frozen GENESIS kernel. The reference contract is not the kernel.
- Operator success on natural text, language coverage, transfer, or independent confirmation.
- Whether any single expected outcome in V01 is wrong. Some are: see the instrument-ambiguity rows. Changes to expected outcomes are made only in V02, with a ledger.

## 9. Disposition

- G1 (V01, intervention arm): **FAIL**, preserved.
- G1 (V01, native arm): not separately gated. Native agreement 12/47 is reported; native shows the same labelling defect.
- Successor: `workbench/cwb_v02.json` and `workbench/harness/operator_v02.py`, with their own disposition (see the V02 receipts). The V02 disposition does not clear the V01 FAIL.
- Prospective audit execution remains prohibited. G2 and G3 are not passed.

## 10. Receipts referenced

- `receipts/G1_EVALUATION_V01.json`
- `receipts/CWB_VALIDATION_V01.json`
- `workbench/cwb_v01.json`, `workbench/validate_cwb_v01.py`, `workbench/harness/operator_v01.py`, `workbench/harness/g1_eval_v01.py`
