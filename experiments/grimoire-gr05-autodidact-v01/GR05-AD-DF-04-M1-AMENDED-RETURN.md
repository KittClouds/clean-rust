# GR05 AD-DF-04 · amended M1 preflight return (P_9, T_univ', T_test)

Date: 2026-12-16. Authority: owner GO "exposed-only amended M1 preflight + P_9 Tier-1 learnability check, local only", after the scientific review of the M1 FAIL.

**Status: amended M1 PASS on 300 exposed renamings.** Stopped here for review. The chasm arms A-E and the R0-R4 sweeps were not built or run. No fresh seed was generated, no predictions were frozen, nothing was pushed, merged, tagged or promoted, and Environment C was not touched.

Receipt: `receipts4/m1-amended-preflight-exposed-a002.json` (script `sidecar/ad4/m1_amended4.py`, 300 renamings per family, 58 s).
Seeds: 30271 (T_univ'), 30272 (T_test), 30273 (P_9 Tier-1 instances and learners). All inside the exposed block 30000-30999.

## 1. Errata and scope, as accepted in review

- **P_9 (review item 1):** `(U & V) & ((U | W) & X) -> U & (V & X)`, size 9 -> 5. Sound identity on all 256 worlds of 4 atoms.
- **Family C (item 2):** out of the unconditional gate. Not re-run here. D_cond stays a guard-level finding (M11).
- **Decoy (item 3):** `d & (e & h)` dropped from forward calibration. The structural decoy remains (100% R3 tie). The historical receipt `calib4-exposed-a001.json` still contains the dropped variant; it is kept as a record, not as a result.
- **Brief section 7 errata:** T_match has 5 OR nodes, not 3 (the two inner `b|c` and `a|c` plus the root and the two `X|` nodes). The counts for AND (6) and NOT (2) are right. The descriptor tie is unaffected.

## 2. Size discrepancies to note

- **T_univ' is 25 nodes as written, not 23.** The GO gives 23 -> 17 -> 9. The formula `P_9 LHS(U = d&(e&g), V = a&(b|c), W = h, X = b&(a|c))` has 25 nodes. The P_9 hop (17) and final (9) match the GO, so only the source size differs.
- **T_test P_9 hop is 17, not 15.** The match binds the mirror orientation (U = E2, V = E1|E3, X = E1), so the hop gives `E2 & ((E1|E3) & E1)`, 17 nodes. Local8 then absorbs the inner AND to 9. The full path is 23 -> 17 -> 9, which matches the GO.

## 3. Gates (300 renamings each)

| Target | Gate | Result | Value |
|---|---|---|---|
| T_univ' (Tier-2, 7 atoms) | G1 essential <= atoms present | 300/300 | - |
| | G2 census7 savings = 0 | **300/300** | mean 0.0 |
| | G3 Local8 savings = 0 | **300/300** | 0 |
| | G4 post-P_9 Local8 unlock > 0 | **300/300** | 25 -> 17 -> 9, unlock 8.0 |
| T_test (Tier-3, 6 atoms) | T1 census7 savings = 0 | **300/300** | 0 |
| | T2 Local8 savings = 0 | **300/300** | 0 |
| | T3 P_9 == 0 (law absent from census7; census7 savings on the P_9 instance = 0) | **300/300** | P_9 in census library: False |
| | T4 D_univ removes 14 (23 -> 9), identity on 4^6 worlds | **300/300** | 14 |

Every census7 answer is sound on all worlds. Every D_univ rewrite is an identity on all worlds.

## 4. P_9 Tier-1 (4 atoms, LHS on atomic U, V, W, X)

| Check | Result |
|---|---|
| P1 census7 savings on the LHS = 0 (census7-irreducible) | **300/300** |
| P2 Local8 emits an equivalent size-5 term (9 -> 5), checked on all 4^4 worlds | **300/300** |
| P3 fresh exp learner (census bootstrap, verified AU) acquires a sound P_9 law from the Tier-1 instance | **300/300** |

Two points on P3:

1. **The acquisition is by Local8.** The learner's gap is built from `support.improve` (`learner3.py`), and the census library cannot reduce the LHS.
2. **The acquired law is P_9 up to renaming and associativity of the RHS, not the literal form.** All 300 acquisitions are the same law, `((a&b)&(c&(a|d))) -> (b&(a&c))`. Its RHS is `V & (U & X)` rather than `U & (V & X)`. It is truth-equal to P_9 on the same renaming. The strict joint-canonical match is **0/300**. The acceptance test used here is: canonical LHS equal under renaming, and RHS truth-equal under the same renaming.

## 5. What this does not show

- The arms A-E and R0-R4 were not built, so no chasm-fork or key-tie payoff is measured.
- Family C is excluded, so the guard path for D_cond stays untested in sweeps.
- "P_9 == 0" was read as census7 savings on the P_9 instance and the absence of a P_9 law from the census library. If the GO meant something else, T3 needs restating.
- The census library is the census bootstrap at depth 7 as built here (41 laws, max LHS size 7).

## 6. For review

1. Confirm the T_univ' source size: 25 as written, or a different formula that gives 23.
2. Confirm that the AC-variant acquisition (`V & (U & X)`) counts as acquiring P_9 for the M1 gate. If the strict form is required, P3 fails 300/300 and the learner's AU output needs a canonical-association rule.
3. Confirm the T3 reading of "P_9 == 0".

Only after these are confirmed would the A-E and R0-R4 sweeps be built.
