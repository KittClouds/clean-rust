# ROB-01A Collision and Ambiguity Atlas v01

Identity-confusion table for the F (medium) inspections on the audit split. Each row classes an inspected passage by its emitted text class and its identity label relative to the target. No arm is credited with identity.

## Surface class versus identity label (F, medium, audit)

| Emitted class | Identity label(s) | Count | Interpretation |
|---|---|---|---|
| NOTATION | same | 48 | notation_dot 16, mention_dot 8, repeated_dot 8, notation_billing 8, notation_three 8 |
| NOTATION | distinct | 35 | namespace_other 24, namespace_collision_notation 11 (namespace copies of the target) |
| NOTATION | unresolved | 16 | hidden twins (identical text, premise hidden) |
| COMPACT_COLLISION | distinct | 8 | no false notation |
| REVERSED | related_non_equivalent | 16 | reversed components are not ordered correspondence |
| COALESCED | unresolved | 8 | joined components with no separator |

## Reading the atlas

- **NOTATION is not identity.** Of 99 NOTATION emissions, 48 point to a same-identity passage, 35 to distinct namespace copies, and 16 to hidden twins that cannot be resolved from text. A surface class cannot separate these. Any downstream identity claim would need a non-text premise, which this route does not have.
- **Namespace substitution.** The 35 distinct NOTATION cases are namespace copies (`namespace_other` and `namespace_collision_notation`). The classifier ignores namespace by design. Defect 6 is therefore a limitation, not a pass. Scope (S) only reorders, and it did not change the inspected set.
- **Compact collisions** are classed COMPACT_COLLISION, not NOTATION, in all 8 cases. The boundary check (defect 3) holds.
- **Reversed components** are classed REVERSED and labelled related_non_equivalent in all 16 cases. None is classed as ordered correspondence.
- **Hidden twins.** 80 twin pairs share identical text. Observed classes are identical for each pair (defect 11). Identity is unresolved, so no arm can separate twins.
- **Coalesced fragments** are unresolved in all 8 cases.

## Class totals (all arms and budgets, audit, class table in `defects_audit.json`)

Dominant classes by arm: EXACT and NOTATION carry all identity-relevant emissions. PARTIAL covers prefix, adjacent, decimal and cross-segment cases. NONE covers the remainder. Crowd passages (2,048 NONE) are the flooding background used to test the posting cap (defect 12).

## Identity credit

None. No arm emits `same` as an identity. This is the central rule of the instrument and it held.
