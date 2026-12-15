# ROB-01B Conflict and Ambiguity Ledger v01

## Genuine conflicts (F11, even roots)

- Audit: 2 reference CONFLICT decisions (one root, two query-candidate decisions on the same proposition, one per statement).
- V3 (preserve): reports CONFLICT on 2 of 2, at medium and high budget. At low budget it abstains (truncation).
- V2 (order): reports SAME or NOT_SAME, selecting the earlier statement. Both audit conflicts are missed. This is the designed failure
  mode of silent source-order selection. Recorded as a rejected mechanism.
- V1: no relation extraction, so it cannot see the conflict. Abstains.

## Apparent conflicts (F11, odd roots)

Two sources disagree only because of scope or time. Audit: 10 apparent-conflict decisions.

| Apparent source | Mechanism that resolves it | V3 high result | V2 high result |
|---|---|---|---|
| different namespaces (ops, depot) | scope tag match | correct (SAME / NOT_SAME), no CONFLICT | correct on scope; wrong on time (see below) |
| non-overlapping validity (2024–2025 vs since 2026) | temporal applicability | correct (SAME at 2025, NOT_SAME at 2026), no CONFLICT | SAME at 2026 (time-blind) |
| unscoped query, scoped records | scope mismatch | UNRESOLVED (correct) | SAME (time-blind statement) |

V3 reports 0 false CONFLICT on the 10 apparent cases. V2 reports 0 false CONFLICT but 6 unsupported commitments in F11 (time-blind).
V2's F11 errors are: SAME where the reference is CONFLICT (2), SAME where NOT_SAME (2), SAME where UNRESOLVED (2).

## Temporal ambiguity (F10)

Audit: 15 F10 decisions. V3 high matches all 15. V2 commits SAME or NOT_SAME outside the validity window on 9 decisions (6 SAME, 3 NOT_SAME), all time-blind errors.

## Unresolved reasons that cover ambiguity

At high budget (V3, audit): scope_mismatch 9, time_outside 6, time_unknown 3, modal_excluded 15, operand_not_located 9, disjoint_unauthorized 36.
These are abstentions with reasons. They are not commitments and they do not enter precision.

## Hidden-premise ambiguity (F12)

Six twin or binding decisions. All return UNRESOLVED at high budget (defect 20 passes). The four-region plan truncates at medium budget.

## Non-merging rules

No transitive closure: the F12 pair A≡C and C≡B does not yield A≡B. Lineage relations (succession, fork, implements, derived) and family membership are never merged into identity.
