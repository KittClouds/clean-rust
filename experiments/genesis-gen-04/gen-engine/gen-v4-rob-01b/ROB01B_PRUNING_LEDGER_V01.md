# ROB-01B Pruning Ledger v01

Decision rules and gates as frozen in `ROB01B_PREREGISTRATION_V01.md`. Outcomes are recorded without redefinition after results.

| Mechanism | Outcome | Basis (audit unless stated) |
|---|---|---|
| U, unresolved baseline | Retained as the abstention reference | 0 commitments; 2 missed CONFLICT |
| P, surface-match shortcut | **Rejected as an identity mechanism** | 14 unsupported SAME of 25 commitments (precision 0.44). H1 supported |
| V1, grammar and scope | **Retained as the notation and scope layer** | 25 of 25 correct, no unsupported commitment. Cannot resolve relation-only cases (9 of 33 SAME). Reads only its own passages within budget |
| V2, grammar plus relation vocabulary, time-blind, source-order conflicts | **Rejected in this form** | 12 unsupported SAME, 3 false NOT_SAME, 2 missed CONFLICT. Every error is a designed failure: time-blind (F10, F11) or source-order selection (F11) |
| V3, V2 plus temporal validity, scope, evidence accumulation and conflict preservation | **Advances as the candidate verifier on this instrument, with the caveats below** | 64 of 64 correct commitments at high budget; 0 unsupported SAME, 0 false NOT_SAME, 0 false CONFLICT, 2 of 2 CONFLICT detected |
| Truncation withholding | **Retained (defect 21 PASS)** | 0 commitments on truncated reads. Low budget yields no commitments |
| Medium budget (2 regions, 1,024 bytes) | **Retained as the cheapest route with zero errors** | 58 correct, 0 wrong. Loses the four-region F12 plans |
| Low budget (1 region, 256 bytes) | **Pruned as an operating point** | 0 commitments under the truncation policy |
| Out-of-vocabulary relation phrasing | **Not handled; recorded as a vocabulary gap** | F8 audit: 3 explicit-binding decisions abstain (defect 1 FAIL) |
| Natural-source transfer | **Not claimed (panel not built)** | Shortfall, see source family manifest |
| ROB-01C | **Not initiated** | See findings: the gate passes only on the synthetic instrument, and the natural panel and vocabulary breadth are not established |

## Gate status

- Advancement gate (preregistration §7): useful correct supported-identity yield across audit roots: 27 of 36 roots have at least one correct
  V3 commitment, with 64 correct commitments over 151 decisions (yield 0.42). Zero unsupported same-identity commitments under the declared
  contract. **The gate's numerical criteria pass on the synthetic audit.**
- Defect condition: control 1 FAILs. Under the protocol, the affected conclusion (explicit binding beyond the declared vocabulary) is withheld. This
  leaves the gate passing only for the declared vocabulary on this instrument.
- Scope of the gate: synthetic, templated, controlled instrument. It is not a natural-source result.
