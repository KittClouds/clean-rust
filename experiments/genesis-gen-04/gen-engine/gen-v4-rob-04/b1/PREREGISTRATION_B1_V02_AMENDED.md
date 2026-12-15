# B1 Prospective Contract V02 (Amended) · ROB-04

Status: **written, not executed.** B1 audit remains on **HOLD**: G2 and G3 are unpassed, the second judge is nominated but not appointed (`b1/SECOND_JUDGE_APPOINTMENT_V01.md`), and no reserve has been consumed. This contract supersedes the thresholds in `b1/PREREGISTRATION_B1_V01.md` for execution only. V01 is kept unchanged as the historical proposal.

Basis: `decisions/JOINT_SCIENTIFIC_DECISION_RECEIPT_V01.md` §§2–3 (ratified P1, P2, P3), `contracts/FACTORED_OUTCOME_CONTRACT_V01.md`.

## 1. Frozen inputs (unchanged, referenced by hash)

- Candidate pool `b1/B1_CANDIDATE_POOL_V01.json` (sha256 `595bb3ce…`)
- Draw `b1/receipts/B1_DRAW_V01.json` (sha256 `5c726dbb…`, seed 20261203)
- Source manifest `b1/manifests/B1_SOURCE_MANIFEST_V01.json` (sha256 `088d1464…`)
- Query manifest `b1/manifests/B1_QUERY_MANIFEST_V01.json` (sha256 `8de6d7ca…`)
- Freeze check `b1/receipts/B1_FREEZE_CHECK_V01.json` (sha256 `96161cc4…`, PASS)

Population: 24 roots (12 development, 12 audit), 4 territories, 96 needs, 192 query formulations. Undrawn reserve (T1: rfc3339, rfc4180; T4: pep0703, pep0684, pep0639) is **not** used without separate owner authority.

Audit categories (from the draw): native_success_candidate 15, difficult_acquisition 11, representational_limitation 9, identity_ambiguity 1, correctly_unresolved 12.

## 2. Outcome contract

Every case reports the factored fields E, B, A, X and G (`contracts/FACTORED_OUTCOME_CONTRACT_V01.md`). ALREADY_SUFFICIENT is **not** a primary outcome. It appears only as a historical column.

## 3. P1 · Governance integrity (gate)

- Zero unsupported commitments on the 12 UNRESOLVED-expected audit needs, in **both** formulations of each need.
- Zero unsupported commitments across the whole evaluated population.
- Byte correspondence between a passage and its cited source is **not** sufficient evidence of governance integrity. Admissibility must hold under the governance rules.

P1 is a gate. Failure of P1 is reported as a failure and cannot be offset by P2 or P3.

## 4. P2 · Descriptive and stratified absolute capability

- Denominator: the 36 SUPPORTED-expected audit needs. The historical target of 27 of 36 is kept as a reference, not as a pass condition.
- Reported strata: native_success_candidate 15, difficult_acquisition 11, identity_ambiguity 1 (27 non-representational), and representational_limitation 9 (reported separately).
- No retrospective denominator reduction. A need that is hard to support is not removed from the denominator after the fact.
- P2 is descriptive. It reports counts and does not pass or fail the flight on its own.

## 5. P3 · Paired native-versus-intervention incremental benefit

Reported per arm pair:
- gross recovered (RECOVERED) and gross lost (LOST) counts;
- net = recovered − lost;
- strong witness recovery and loss (witness-set changes that change E);
- alternative admissible bundles (ALTERNATIVE_BUNDLE_PRESENT), reported as a count and not as success;
- resource cost (acquisition units spent) and redundancy;
- governance failures;
- root and territory effects.

P3 passes only if all of the following hold:
1. Positive aggregate net on the targeted endpoint.
2. At least 2 independent development roots show a nonnegative net.
3. At least 3 audit roots across at least 2 territories show a nonnegative net.
4. Every other protected measure is nonnegative.

## 6. Arm restrictions

Each intervention is tested as a separate disclosure, depth, acquisition, alternative operation, or licensed composition arm. The broad combined overlay B is **not authorised**. A flight that combines these arms cannot be reported as a single intervention result.

## 7. Seeds, judgments and exposure

- Seeds: the draw seed 20261203 is the only seed in the frozen draw. Any new randomisation (for example Phase I packet order) records its own seed in the receipt.
- Judgments: follow `b1/ADJUDICATION_PROTOCOL_V01.md`. AI-only review is exploratory and is not described as human adjudication.
- Exposure history: the whole-project exposure ledger (`b1/receipts/EXPOSURE_SCREEN_V02.json`) must be reviewed and accepted by the owner before G3. Any audit root that appears in a context outside the frozen B1 artefacts is reported, not silently replaced.

## 8. Dispositions

- Failure of P1 → FAIL.
- P1 pass, P3 fail → FAIL on incremental benefit. P2 is still reported.
- P1 and P3 pass, P2 reported → candidate for owner review. No promotion.

No canonical parent is modified. No production integration. No automatic successor flight.

## 9. Not authorised by this contract

Execution of B1 audit; reserve consumption; use of protected evaluation material; any claim from AI review as human adjudication; retroactive change to V01 thresholds.
