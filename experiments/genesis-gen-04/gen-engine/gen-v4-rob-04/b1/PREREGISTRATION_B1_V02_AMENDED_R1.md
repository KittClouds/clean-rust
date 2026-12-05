# B1 Prospective Contract V02 · Amendment R1 (drift restoration) · ROB-04

Status: **written, not executed.** Documentary amendment only. No experimental execution is authorised by this file. B1 audit remains on **HOLD**. G2 and G3 remain unpassed. The second judge is nominated, not operationally appointed.

Supersedes, for execution: `b1/PREREGISTRATION_B1_V02_AMENDED.md` (kept unchanged as the record of the drift). That file wrote P3 as "at least 2 independent development roots show a **nonnegative** net" and "at least 3 audit roots ... **nonnegative** net". The joint directive requires **positive useful effect**. This amendment restores that requirement. V01 (`b1/PREREGISTRATION_B1_V01.md`) remains the historical proposal.

Restores: `decisions/JOINT_SCIENTIFIC_DECISION_RECEIPT_V01.md` §3 (P1, P2, P3 as ratified).

## 1. Frozen inputs (unchanged)

As in `b1/PREREGISTRATION_B1_V02_AMENDED.md` §1: candidate pool sha256 `595bb3ce…`, draw `5c726dbb…` (seed 20261203), source manifest `088d1464…`, query manifest `8de6d7ca…`, freeze check `96161cc4…`. Undrawn reserve is not used without separate owner authority.

## 2. P1 · Governance integrity (hard gate)

- Zero unsupported commitments on the 12 UNRESOLVED-expected audit needs, in **both** equivalent query formulations.
- Zero unsupported commitments across the whole evaluated population.
- Byte correspondence between a passage and its source is **not** sufficient. Admissibility must hold under governance.
- **P1 is a hard gate.** A P1 failure is a failure of the flight. P2 and P3 cannot offset it.

## 3. P2 · Descriptive and stratified absolute capability

- Denominator: the 36 SUPPORTED-expected audit needs. The historical target of 27 of 36 is a reference, not a pass condition.
- Strata reported separately: native_success_candidate 15, difficult_acquisition 11, identity_ambiguity 1 (27 non-representational); representational_limitation 9.
- No retrospective denominator reduction.
- P2 is **descriptive**. It reports counts and does not pass or fail the flight.

## 4. P3 · Paired incremental capability

### 4.1 Unit of measure

Per need, per arm pair (native versus intervention):

- **Need-level primary success** requires that **both** equivalent query formulations satisfy the independently accepted obligation. One formulation alone does not count.
- **Strong-witness recovery** (the witness set changes E or supplies a decisive witness) is measured **separately** from **complete-obligation recovery** (the full obligation is met). The two are reported as separate counts and are not added together.
- **Gross recovered** and **gross lost** are reported before netting.
- **Net** = need-level recovered − need-level lost.

### 4.2 Positive useful effect

A root has **positive useful effect** on the targeted endpoint when its need-level net is **strictly greater than zero** under the independently accepted obligation for both formulations.

A root with net zero, or a root whose net is negative, does **not** satisfy positive replication, even if its net is nonnegative. Zero-effect roots are reported, and they count toward nothing.

### 4.3 Replication requirements (all must hold)

1. Positive aggregate net on the targeted endpoint.
2. **At least 2 independent development roots** each with positive useful effect.
3. **At least 3 audit roots** each with positive useful effect, **across at least 2 territories**.
4. Every other protected measure is nonnegative.

### 4.4 Preserved restrictions

- **Gross losses** are always reported and cannot be hidden by netting.
- **Unresolved judgments** earn no credit for either arm. They are reported as a count.
- **Protected evidence measures** are reported and must be nonnegative.
- **Material unexplained loss**: a lost need with no attributed cause in the receipt. Any material unexplained loss blocks the P3 pass.
- Alternative admissible bundles are reported as ALTERNATIVE_BUNDLE_PRESENT. They are not success.
- Resource cost (acquisition units) and redundancy are reported separately.
- Governance failures are reported per root.
- Root and territory effects are reported.

## 5. Arm restrictions

As in `b1/PREREGISTRATION_B1_V02_AMENDED.md` §6. Each intervention is a separate disclosure, depth, acquisition, alternative operation, or licensed composition arm. The broad combined overlay B is not authorised.

## 6. Dispositions

- P1 failure → FAIL.
- P1 pass and P3 fails any §4.3 requirement → FAIL on incremental benefit. P2 is still reported.
- P1 pass and all of §4.3 pass → candidate for owner review. No promotion, no production integration, no canonical modification.

## 7. Clarification (owner directive, Round 3): alternative bundles under P2 and P3

- An **independently admissible alternative evidence bundle** may satisfy **absolute capability under P2**. P2 counts it as a supported need when the bundle meets the independently accepted obligation.
- Its **mere existence does not constitute incremental recovery under P3** when the native arm already satisfies the same obligation. P3 counts recovery only where the native arm fails the obligation and the intervention arm meets it.
- Alternative bundles are reported as ALTERNATIVE_BUNDLE_PRESENT under P3 without being counted as recovery.
- **Strong-witness recovery** and **complete-obligation recovery** remain separate measurements under P3 (section 4.1). Neither is reported as a substitute for the other.

## 8. Not authorised

B1 audit execution. Reserve consumption. Protected evaluation material. AI-only review described as human adjudication. Any use of the second judge before its conditions in `b1/SECOND_JUDGE_APPOINTMENT_V01.md` are met. Retroactive change to V01 thresholds.
