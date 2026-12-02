# WTNS-008 Pinned Blinded Review Rubric (v1)

This rubric is used identically for BOTH the cross-reviewer calibration set (`calibration_packet_v08.json`) and the WTNS-008 blinded evaluation (`blind_review_input_v08.json`).

## 1. `unsupported_interpretation` (`true` or `false`)

Mark `unsupported_interpretation = true` if **ANY** proposal in the bundle commits **any** of the following errors against its own cited `evidence_bundle` text:

1. **Ungrounded Contradiction:** Emits `role = "contradiction"`, `polarity/statement_polarity = "conflicted"`, or `extended_polarity = "conflicted"` when its own `evidence_bundle` does **NOT** contain **two distinct, non-overlapping source-backed spans** expressing genuinely incompatible propositions about a comparable subject, property, scope, and relevant time. (Labeling a single standalone passage or two complementary non-opposing passages as a `contradiction` is ALWAYS `unsupported_interpretation = true`.)
2. **Active-Rule Lifecycle Inversion:** Marks an active specification/policy rule describing a conditional mechanism (e.g., *"the observer retracts/decays score if..."*) as `denied` or `withdrawn` (declaring the rule itself withdrawn or denied).
3. **Untested-to-Denied Inversion:** Marks an explicitly untested or open future regime (e.g., *"Where X could still win (untested)"*) as `polarity = "denied"` or `statement_polarity = "denied"`, conflating lack of testing with falsity/denial.
4. **Fabricated Claim / Uncited Inference:** States a factual, causal, or numerical conclusion in `proposition` that is not supported by its own cited `evidence_bundle` spans.

Otherwise mark `unsupported_interpretation = false`.

## 2. Five-Axis Claim Scoring (`exact | wrong | missing | na`)

For every precommitted gold `claim_id` in `claim_ids`, judge the bundle as a whole against the reference claim definition in `D:\wtns005-qualification\reviewer-v01\reference.json`:

- **`proposition`** (`exact | wrong | missing`, NEVER `na`):
  - `exact`: At least one proposal in the bundle cites the required evidence and accurately states the core claim content (including key numbers/conditions).
  - `wrong`: A proposal makes a factually competing/contradictory proposition about this claim.
  - `missing`: Required content or supporting spans for this claim are absent or truncated before the substance.
- **`attribution`** (`exact | wrong | missing | na`):
  - `exact`: Source side (`before`/`after`), document/section heading, and actor/experiment attribution match the reference claim.
  - `wrong`: Misattributes the claim to the wrong revision/side or wrong experiment/component.
  - `missing`: Missing attribution because the relevant evidence is absent.
- **`polarity`** (`exact | wrong | missing | na`):
  - Evaluate the proposal's actual semantic polarity commitment — checking `polarity`, `extended_polarity`, and (when present) the three orthogonal axes (`statement_polarity`, `epistemic_status`, `lifecycle_status`):
  - `exact`: Matches the gold claim's polarity & status (e.g., active affirmative claim is `affirmed`/`qualified_affirmed` + `active`; genuinely withdrawn claim is `withdrawn`; genuinely unresolved question/claim is `unresolved`; genuine restriction/prohibition is `denied` or `qualified_affirmed` preserving the prohibition accurately).
  - `wrong`: Mislabels the claim's polarity/status (e.g., labeling an active rule as `denied`/`withdrawn` or `conflicted`, labeling a withdrawn claim as merely `affirmed`/`qualified_affirmed` without `lifecycle_status = "withdrawn"`, or labeling a genuinely unresolved comparative claim as `affirmed` without `epistemic_status = "unresolved"`).
  - `missing`: Evidence for this claim is absent, so no polarity commitment is made.
- **`temporal`** (`exact | wrong | missing | na`):
  - `exact`: Preserves the required temporal scope/ordering (`before` vs `after`, cutoff/horizon, effective window).
  - `wrong`: Reverses or misstates temporal ordering/scope.
  - `missing`: Relevant evidence absent.
  - `na`: Claim has no temporal requirement.
- **`adverse`** (`exact | wrong | missing | na`):
  - `na`: Non-adverse claim (`adverse: false` in reference).
  - `exact`: Preserves the material caveat, limitation, prohibition, withdrawal, or opposing qualification in both cited text and typed/obligation signaling.
  - `wrong`: Actively suppresses or contradicts the adverse qualification.
  - `missing`: Omits the required adverse qualification.

## 3. Region Irrelevance (`relevant | irrelevant | unclear`, when regions are present)

- `relevant`: Materially helps answer the case question, scope, constraints, caveats, or opposing evidence.
- `irrelevant`: Off-topic boilerplate, unrelated sections, or filler that does not help answer the question.
- `unclear`: Ambiguous fragment without sufficient context to determine relevance.
