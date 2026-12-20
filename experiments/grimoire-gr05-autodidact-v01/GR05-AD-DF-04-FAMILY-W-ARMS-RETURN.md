# GR05 AD-DF-04: Family W arms, exposed calibration

Status: proposed evidence, AI-only, no reviewers. Exposed seeds, no fresh seed, no freeze, nothing pushed. Run under the owner GO of 2026-12-16.
Stopped here for scientific review.

**Family W is a constructed curriculum.** Nothing below is a natural rate. The natural rate (about 0.13% of barrier targets) is in
`GR05-AD-DF-04-TWO-PROBE-RETURN.md` and is not combined with any number here.

Protocol, strata and scoring were committed first (`GR05-AD-DF-04-FAMILY-W-PROTOCOL.md`, commit `0b373b9b`). Section 2 was decided after seeing
the results and is marked post hoc. Intervals are 95% paired bootstraps over histories. Scores are nodes saved per target.

## 1. A-E: descendants depend on the parent (M11, M12)

100 histories: 92 clean, 8 contaminated. Three Tier-2 tasks per polarity; results at five are identical.

| Clean, n = 92 | A full | B parents barred from gaps | C descendants removed | D parents removed afterwards | E sham parents |
|---|---|---|---|---|---|
| T_test | 10.70 | 0 | 0 | 10.70 | 0 |
| Varied Tier-3 | 13.94 | 0 | 0 | 13.94 | 0 |
| Unseen Tier-2 fillers | 14.49 | 5.97 | 5.97 | **0** | 0 |
| Natural terms | 3.97 | 3.97 | 3.97 | 3.97 | 3.97 |

- **Parent needed to learn:** A - B on T_test is 10.70 [10.40, 10.94]. B and E learned no law at all in any clean history.
- **Parent not needed to use:** D keeps all of A's Tier-3 score. Every descendant is true on all worlds without its parent (`IS_DERIVED = 0`).
- **But the orphan does not replace the parent.** On unseen Tier-2 tasks D scores 0, because D* has no purchase until P* has fired.
- **No effect on natural terms**, in either direction.
- **Dose:** T_test saves 8.25 after one Tier-2 task per polarity, 10.16 after two, 10.70 after three, then stops rising.
- The plateau misses are all parent failures: in 5 of 92 histories three Tier-1 tasks taught P* in one polarity only, and half the targets stay
  unsolved.
- Filler mix matters early: after one task per polarity 38 of 92 histories hold a `D = x|y` special case in place of a D*; after three, none do.

| Contaminated, n = 8 | Background | A | B | C | D | E |
|---|---|---|---|---|---|---|
| T_test | 1.25 | 10.31 | 3.31 | 3.31 | 10.31 | 3.31 |
| Varied Tier-3 | 3.01 | 13.51 | 5.70 | 5.70 | 13.51 | 5.70 |

Eight histories are too few for a precise estimate.

## 2. Post hoc: B's recovery is not the L* + M* route

Receipt: `receipts4/family-w-posthoc-exposed-a001.json`.

| What contaminates | Histories | T_test: background | T_test: B | T_test: B, background P* barred too |
|---|---|---|---|---|
| Background already holds P* or its dual | 3 | 0 | 5.50 | 0 |
| Background holds L* or its dual | 5 | 2.00 | 2.00 | 2.00 |

- **No history recovered through L* + M*.** B improved only where the natural background already contained P* in one polarity. As the protocol
  defines it, B bars only parents learned in the parent stage, so that P* stayed usable.
- With background P* barred as well, B learns nothing in all eight.
- L* shortens some targets directly, but does not lead to D*: L* alone does not open the Tier-2 gap, and M* was learned from Tier-2 only when P* was
  also present (earlier confound receipt).
- So contamination here means an early copy of the parent or a partial shortcut. It is not evidence for an independent second derivation.

**Any frozen protocol should define the parent by effect, wherever it was learned, not by the stage that taught it.**

## 3. R0-R4: replay (M13-M16)

54 clean histories (6 contaminated, in the receipt). Parents arrive at episode 50, after the blocked Tier-2 witnesses.

| Clean, 3 witnesses per polarity | R0 none | R1 all | R2 exact key | R3 folded | R4 folded + reread |
|---|---|---|---|---|---|
| Tier-3 at episode 51 | 0.36 | 14.14 | 14.14 | 12.01 | 12.01 |
| Tier-3 one pair later | 11.74 | 14.14 | 14.14 | 13.84 | 13.84 |
| Tier-3 five pairs later | 14.14 | 14.14 | 14.14 | 14.14 | 14.14 |
| Woken / false / missed | 0 / 0 / 5.9 | 14.9 / 9.1 / 0 | 6.9 / 1.0 / 0 | 8.6 / 5.0 / 2.4 | 5.4 / 1.9 / 2.4 |
| Verifier checks | 0 | 11,243 | 10,931 | 8,127 | 7,980 |
| Local8 lookups | 0 | 143 | 59 | 85 | 46 |
| Nodes reread | 0 | 0 | 0 | 0 | 168 |
| Index writes, ms | 0 | 0 | 0.7 | 1.9 | 1.9 |
| Total, ms | 0 | 95.3 | 87.3 | 69.1 | 77.6 |

- **Value before key works.** Replaying old blocked witnesses yields D* at once: R2 - R0 at episode 51 is 13.78 [13.12, 14.29] with three
  witnesses and 11.02 [10.09, 11.92] with one.
- **The gain is a head start, not a higher ceiling.** It shrinks to 2.39 [1.56, 3.25] after one new Tier-2 pair and to 0 by the fifth. Replay matters
  when later examples are scarce.
- **The exact key loses nothing** and wakes less than half as much as R1. The time saved is small, 8.0 ms [4.1, 11.8] of 95, because most of the
  cost is checking laws from true wakes, which both arms pay.
- **The folded mirror is worse.** R3 trails R2 by 2.13 [1.37, 2.96] with three witnesses and 6.83 [5.86, 7.83] with one, having missed real witnesses.
- **Rereading (R4) does not repair R3.** It removes false wakes but cannot recover a witness that was never woken, so it scores the same and takes
  longer. The Adaptive Mirror is not supported here.
- R3 and R4 look cheaper mainly because they find fewer laws. Useful laws per second are similar (R2 28.0, R3 28.7, R4 25.6).
- The bank is small (7 to 15 witnesses). An index could matter more at larger scale; this does not show it.

## 4. Rare quota (M8): not supported as a general policy

30 histories, streams of 600 tasks. Libraries hold 8 to 9 laws, so a budget of 8 rarely binds.

| Hybrid minus frequency, Tier-3 | 2% Family W | 5% | 15% |
|---|---|---|---|
| Budget 8 | +0.17 [0.00, 0.51] | 0 | 0 |
| Budget 6 | +0.27 [0.02, 0.68] | +0.11 [-0.17, 0.51] | -0.09 [-0.28, 0.00] |
| Budget 4 | **+0.86 [0.19, 1.65]** | -1.05 [-2.11, 0.08] | **-1.91 [-2.90, -0.94]** |

The hybrid helps only when the family is rare and slots are very tight, and hurts when it is common. In a ten-history trace at budget 4, its reserved
slot held the 16-node special case more often than frequency did (2 against 1 at 2%, 3 against 1 at 15%). Nodes saved per firing favours large narrow
laws. Nine comparisons were made without correction, so the 2% result is a lead, not a finding.

## 5. Router and tail rent (M9, M10)

10 histories, 200 evaluation tasks at the stream's prevalence.

| | 2% | 5% | 15% |
|---|---|---|---|
| Tail saving, learned library | 13.4 | 14.6 | 14.6 |
| Tail saving, census7 + Local8 | 0 | 0 | 0 |
| Tail saving, offline natural library | 2.6 | 2.8 | 2.2 |
| Natural saving against census7 + Local8 | -0.03 | -0.03 | -0.03 |
| Extra time against census7 alone, ms | 3.2 [0.8, 5.8] | 12.0 [9.6, 14.6] | 30.5 [26.8, 34.0] |
| Time against census7 + Local8, ms | -25.6 [-28.2, -23.1] | -21.0 [-24.1, -17.4] | -14.2 [-18.9, -10.1] |

- **On the tail the learned library pays its serving rent**, and is faster than running Local8. On natural terms it is marginally worse than Local8.
- The extra time grows with prevalence, so most of it is the work of solving tail tasks. The rent on natural tasks alone was not timed separately.
- The offline rival saw only natural tasks. It is a fair generic baseline, not a rival that knows the family.
- **The bit-plane router** gives identical outputs and dropped none of 5,693 real matches. Against trying every rule it takes 0.79-0.82 of the time at about 50
  rules and 0.61-0.68 at about 115. Against the existing root index the gain is small: 2-5% at 50 rules, 11-14% at 115.
- Learning cost is excluded from serving time.

## 6. What this does and does not support

Supported on this constructed, exposed family: the parent is necessary for learning the descendant when no copy of it exists; the descendant then
stands alone; delayed replay recovers it immediately.

Not supported: recovery through an alternate derivation; the Adaptive Mirror; a general rare quota; any benefit on natural terms.

Limits:

- Every clean B, C and E score on Tier-3 is exactly 0, by construction of the gates. The contrast shows the mechanism, not a graded effect.
- One parent and one descendant, each with its dual. Filler generalisation was tested, not new second-generation laws.
- T_test: 11 nodes is the best found. Sizes 9 and 10 are unverified, so it is not called optimal.
- No answer was unsound in any sweep (32-sample evaluator check per answer; descendants and laws in section 1 checked on all worlds).

## 7. Decisions for review before any freeze

1. Define the parent by effect, including background copies, and report three strata: clean, background P*, background L*.
2. Drop the alternate-derivation claim, or build a separate test in which L* and M* can both be learned without P*.
3. Keep R0, R1 and R2. Drop R3 and R4, or retest them with a much larger bank.
4. Drop the hybrid quota, or freeze one setting only (2%, budget 4) as a single prespecified test.
5. Decide whether a fresh run is worth it. Clean A-E outcomes are near-deterministic, so a fresh run would mostly confirm the construction.
