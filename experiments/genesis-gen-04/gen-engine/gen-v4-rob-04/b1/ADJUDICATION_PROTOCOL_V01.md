# Independent Evidence-Obligation and Adjudication Protocol V01 · ROB-04 B1

Status: protocol only. **No B1 audit judgment has been made under this protocol.** B1 audit remains on HOLD (G2 and G3 unpassed).

## 0. Principles

- AI review is exploratory evidence. It is never described as human adjudication, and it is never described as independent verification unless that review actually took place.
- Phase I, II and III are separate. A reviewer in one phase does not see the primary judgments that a later phase depends on.
- Disagreement that is not resolved in Phase III earns no credit for either arm.
- The adjudicator does not see the native or intervention arm label until Phase III, and only through the opaque mapping in §3.

## 1. Phase I · Independent evidence assessment

Reviewer: the primary scientist, and the second judge only if appointed under `b1/SECOND_JUDGE_APPOINTMENT_V01.md`.

Packet contents (per need):
- the need text;
- the admissible passages under the arm, with root and revision identifiers;
- the candidate outcome label and witness set, **with the primary judgment removed**;
- the governance exclusion list with reason codes.

Each reviewer records, independently and before seeing the other's assessment:
- the evidence obligation the need imposes (what would have to be shown);
- whether the admitted passages meet it, and which passages do;
- any governance or scope issue.

Phase I output does not contain a final outcome label.

## 2. Phase I packet rules

- The packet must not contain any primary judgment, expected outcome, category label or Phase II key.
- Packet order is randomised with a seed recorded in the receipt.
- The second judge's packet is generated from the same content and is checked for byte equality of the need and passage text against the primary packet.

## 3. Phase II · Opaque blinded outcome assessment

Each (need, arm) pair receives an opaque ID drawn from a random permutation. The mapping from opaque ID to arm and need is held in a sealed file that is not opened until Phase III.

Reviewers assign one of the 9 outcome labels to each opaque item, using the factored contract (`contracts/FACTORED_OUTCOME_CONTRACT_V01.md`) and the evidence obligations from Phase I. They do not assign ALREADY_SUFFICIENT as a primary outcome.

Agreement between Phase II reviewers is recorded per item. Items with no agreement go to Phase III.

## 4. Phase III · Adjudication

Adjudicator: the owner, or a third-party referral named in the owner's decision. The adjudicator's identity and any conflict are recorded.

- The adjudicator sees the Phase I notes and the Phase II labels for each disputed item.
- The adjudicator then unseals the mapping for disputed items only.
- The adjudicator records a final label and a one-line basis.
- If the adjudicator cannot decide, the item is recorded as UNRESOLVED and earns no credit.

## 5. Scoring rule

- Items with Phase II agreement are scored by that label.
- Items resolved in Phase III are scored by the adjudicated label.
- Items unresolved after Phase III are scored as no credit for either arm and reported as a count.
- No result from this protocol is described as human adjudicated unless the Phase III adjudicator is a human who made the decision personally.

## 6. Receipts

Each phase writes a receipt with: reviewer identity, packet hash, seed, timestamp, and exposure declaration reference. Receipts for AI review carry the label `ai_only` and are classed exploratory.

## 7. Not authorised here

- Opening the sealed mapping before Phase III.
- Any use of the B1 audit population by a reviewer whose exposure declaration is missing.
- Reusing the Phase II labels to tune the operator.
