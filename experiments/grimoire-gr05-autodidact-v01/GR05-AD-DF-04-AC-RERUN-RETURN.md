# GR05 AD-DF-04: bracketing-independent learner and Family V rerun (exposed only)

Status: proposed evidence, AI-only, no reviewers. Exposed seeds, no fresh seed, no predictions freeze, nothing pushed.
Authorised by the owner's "Build and rerun" (2026-12-16). Receipt: `receipts4/ac-rerun-exposed-a001.json`.
Code: `sidecar/ad4/ac4.py`, `ac_sweep4.py`. Tests: `sidecar/tests/ad4_ac_tests.py`.

## 1. Result

**The fix works, and it removes the effect it was meant to protect.** Once bracketing is ignored, P_9 is ordinary absorption,
`a & (a|b) -> a`, which census7 already contains. There is no parent law to acquire, no barrier and no second generation.

- Tier-1 leaves no gap in any of 30 histories, so P_9 is never acquired. Arms B-E and R0-R4 cannot be formed.
- census7 alone, with no learning, shrinks all 1,200 Tier-2 targets, by 11.7 nodes on average.
- With no learning it also beats the earlier learner's best arm (A, 20 shapes): 5.64 against 4.11 nodes on held-out T3.

**This reinterprets the Family V sweep.** Its numbers stand, but the 2.90 nodes credited to second-generation laws were mostly the
learner working around a matcher that could not regroup operands. They are not evidence of building on new knowledge.

## 2. What was built

Terms are flattened, so `a&(b&c)` and `(a&b)&c` are the same object. A rule may match any subset of an operand group, and a
variable may stand for several operands. Local8 is asked about operand subsets, so a law is learned without its surrounding
context. Canonical forms ignore bracketing, operand order and names.

Tests: 400 random terms give the same size after random rebracketing and renaming, all sound; 324 planted rule instances found;
the learner reaches the same laws on a renamed, rebracketed stream.

## 3. Rerun on the same histories and shapes

Nodes saved per target, 30 histories:

| Solver | Held-out T3 | T3 without context | Natural |
|---|---|---|---|
| Old census7 | 0.00 | 0.00 | 3.10 |
| Old arm A, 10 shapes | 3.12 | 0.39 | 3.12 |
| Old arm A, 20 shapes | 4.11 | 0.39 | 3.12 |
| **New census7, no learning** | **5.64** | **5.83** | **3.43** |
| New learner, 10 shapes | 5.71 | 5.90 | 3.47 |
| New learner, 20 shapes | 5.75 | 5.95 | 3.49 |
| New learner plus Local8 at inference | 5.88 | 6.11 | 3.60 |

Old arm A is averaged over all 30 histories here; the earlier note's primary figures used 27.

| Contrast, 20 shapes unless stated | T3 | Natural |
|---|---|---|
| New census7 minus old arm A | 1.52 (1.08, 2.03) | 0.32 (0.29, 0.33) |
| Experience: new learner minus new census7, 10 shapes | 0.07 (0.01, 0.14) | 0.03 (0.01, 0.06) |
| Experience: new learner minus new census7 | 0.11 (0.03, 0.21) | 0.06 (0.03, 0.09) |
| Learned laws used while building gaps, minus not used | 0.00 exactly | 0.00 exactly |

- **The bracketing dependence is gone.** Histories 8 and 20, where the old learner got 0 and 0.80 on T3, now score 5.95 and 5.45.
- **The context limit is gone.** Targets without the context operand are now helped as much as those with it.
- **Second generation: none.** No learned law came from a gap shaped by an earlier learned law, in any history.
- **Experience adds little.** It improves 7 of 600 T3 targets and 11 of 900 natural scorings, and worsens none. The natural intervals
  cover histories only; all histories share the same 30 natural tests.
- **Little is left to gain by this route.** Adding Local8 at inference saves only 0.13 (T3) and 0.11 (natural) more.
- Unsound outputs: 0. All learned laws are sound.

## 4. Replay

All 300 Tier-2 tasks placed before P_9 are already shortened on arrival, and P_9 never arrives. No witness waits for a later key, so
R0-R4 have nothing to compare. The earlier replay gain shares the same cause as the descendant gain. R2's exact index did its job, but
its benefit is unproven on any problem that survives this fix.

## 5. Correction

I recommended this fix as a way to make the second-generation result robust. I should have checked P_9 against census7 modulo
association first. The brief asks for exactly that in section 2 ("census7 (even mod AC)"), and neither the amended M1 gates nor my
G1-G8 tested it. Every chasm gate so far used a matcher that respects bracketing.

## 6. Limits

- The new matcher costs more per natural target in this code (0.20 ms against 0.11 ms, one timing pass, not a benchmark).
- Operand groups wider than 10 are searched by pairs and triples only. The variable-binding search is exponential in the worst case.
- This rules out P_9 and Family V. It does not show that no genuine two-step chasm exists.

## 7. For review

1. Use `ac4` as the baseline from here on. A stronger static solver is the fair comparison, and it improves natural tasks by 0.32 nodes,
   more than any learning effect measured in AD-DF-04.
2. Do not freeze predictions on Family U or V.
3. Before designing a third family, test whether a two-step chasm exists at all under this matcher: search for a verified law, absent
   from the new census7 and learnable by Local8, whose use opens a gap that Local8 over operand subsets cannot already see. If a broad
   search finds none, AD-DF-04's central question has a negative answer for this solver.
