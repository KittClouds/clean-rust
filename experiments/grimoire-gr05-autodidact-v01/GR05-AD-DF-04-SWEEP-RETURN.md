# GR05 AD-DF-04: sweeps A-E and R0-R4 (exposed only)

Status: proposed evidence, AI-only, no reviewers. Exposed seeds only (block 30000-30999). No fresh seed, no predictions
freeze, nothing pushed. Authorised by the owner's "Build the sweeps" (2026-12-16). Family C stays excluded.

Receipt: `receipts4/sweep4-exposed-a001.json`. Code: `sidecar/ad4/sweep4.py`. Tests: `sidecar/tests/ad4_sweep_tests.py`.

## 1. Result

**Family U cannot test second-generation learning.** Once the learner has P_9, the descendant D_univ is redundant, so no
arm acquires a descendant and replay has nothing to unlock. The sweeps ran and returned a null on every descendant and
replay question. The harness does detect the effect when one exists (section 4).

**The parent law itself is valuable.** With P_9 the learner saves 14 nodes of 23 on every T_test target and 8 of 25 on
T_univ'. Without it, or with the sham, it saves 0.

## 2. Why: two facts the M1 gates did not check

1. **D_univ follows from P_9 and census7.** Its left side is itself a P_9 instance:
   `(a&(b|c))&(b&(a|c)) -> a&b` in two steps, P_9 then the census absorption law `(a&b)&(a|c) -> a&b` (learned P_9) or
   `a&(a|b) -> a` (literal P_9).
2. **No Local8 gap is left after P_9, in either form.** Learned P_9 (`V & (U & X)`) takes T_univ' from 25 to 17 and stops:
   V and X are not adjacent and Local8 finds nothing. Literal P_9 takes it from 25 straight to 9 by rewriting alone.

**Correction to the amended M1 return.** M1 was reported as a pass. G4 applied the literal P_9 once at the root and then
called Local8; it never ran the full normaliser and never used the law the learner acquires. Under either, the gap is
closed. The G4 figure is right for what it computed, but it does not show that a descendant can be learned. The statement
that the AC variant was only a naming question was also wrong: the variant changes the Tier-2 result (17 against 9).

## 3. Arms A-E (20 histories, 60 natural background tasks each)

Nodes saved per target, mean over the 19 histories with a fresh P_9 acquisition. In the other history, the natural
background had already taught the learner P_9.

| Arm | U-learned, T_test | U-literal, T_test | K-control, Tier-3 |
|---|---|---|---|
| A Full | 14.0 | 14.0 | 6.00 |
| B P blocked in gap construction | 14.0 | 14.0 | 0.74 |
| C Descendants removed | 14.0 | 14.0 | 0.74 |
| D P withheld, descendants kept | 0.0 | 0.0 | 6.00 |
| E Sham | 0.0 | 0.0 | 0.74 |
| census7 | 0.0 | 0.0 | 0.00 |
| D_univ injected, P withheld | 14.0 | 14.0 | - |
| D_univ injected on top of A | 14.0 | 14.0 | - |
| Histories with a second-generation law (A / B / E) | 0 / 0 / 0 of 19 | 0 / 0 / 0 of 19 | 17 / 0 / 0 of 19 |

- A minus C on Family U is exactly 0: D_univ adds nothing to a learner that has P_9.
- A minus E on Family U is 14, all of it from P_9 itself.
- In K-control, two histories had already learned an equivalent descendant from natural tasks, which is the 0.74 floor.
- Natural targets: 3.11 nodes saved in all five arms (census7 3.10). No regression, no measurable gain.
- Unsound outputs: 0 in every arm and regime.

## 4. K-control: a positive control, not a campaign family

Same P_9 scaffold, with `U = !d&(a&b)` and `X = a&(b|d)`. P_9 plus census7 cannot reduce `U & X`; Local8 can. The target
goes 27 -> 18 (P_9) -> 12 (Local8), and the learner acquires `a&((b&(c&d))&(c&(d|e))) -> a&(c&(b&d))`, sound on all worlds.
The pair was found by search and chosen because it leaves a gap, so its success shows only that the harness works. It is
not evidence about how often such chasms occur.

## 5. Arms R0-R4 (20 histories; Tier-2 at episodes 1-40, P_9 at 50)

18 histories with a fresh P_9 acquisition (two had it already). Bank of 32; it held 18 witnesses on average, 12.2 of them
unlockable. Means per history.

| Arm | Woken | False wakes | Missed | U-learned gain over R0 | K gain over R0 at ep. 51 | K wake + write, ms |
|---|---|---|---|---|---|---|
| R0 forward only | 0 | 0 | 12.2 | - | - | 0 |
| R1 exhaustive replay | 18.0 | 5.8 | 0 | 0 | +6.0 | 107 |
| R2 exact gap-coded index | 12.2 | 0 | 0 | 0 | +6.0 | 104 |
| R3 folded attention | 18.0 | 5.8 | 0 | 0 | +6.0 | 109 |
| R4 R3 with spine reread | 12.2 | 0 | 0 | 0 | +6.0 | 112 |

- **Family U:** all arms tie at 14.0 on T_test, including R0. Replay pays nothing.
- **Key tie:** the structural decoy ties with the real target in R3 every time, so R3 wakes it. R2 and R4 separate it.
- **K-control:** replay acquires the descendant at episode 50. R0 acquires it at the next Tier-2 arrival (episode 60 here)
  and is then level. Replay buys time, not a better final library.
- **Cost:** R1-R4 differ by about 5%, because one generalisation step dominates. That is not enough to rank them by time.
  The counted work ranks R2 best: fewest wakes with no misses and no reread.
- Raw spines were unchanged in every history.

## 6. Proposed screens (unfrozen brief thresholds)

| Screen | U-learned | U-literal | K-control |
|---|---|---|---|
| M2 zero unsound | pass | pass | pass |
| M4 second generation | **fail** | **fail** | pass (89%) |
| M5 descendant utility | **fail** | **fail** | pass |
| M6 orphan survival | not testable | not testable | pass |
| M7 beats sham (savings and second generation) | **fail** (savings only) | **fail** (savings only) | pass |
| M13 value before key | **fail** | **fail** | pass |
| M14 key-tie separation | pass | pass | pass |
| M16 replay beats forward | **fail** | **fail** | pass |
| M16 R3 beats R2 | no | no | no |

The kill rule points to dropping R3 in all regimes. On Family U it also points to dropping replay, but Family U gave replay
nothing to find, so that is not a fair test of replay.

## 7. Limits

- All renamings of a family become one canonical task. The earlier "300/300 renamings" and the repeated targets here are
  one structural case each. Replication is over background histories only, so the zero-width intervals on Family U mean a
  deterministic outcome, not a precise estimate.
- R3 follows my reading of the brief's key formula (online least-mean-squares fold, same wake budget as R2, exact ties
  included). Another reading could rank natural tasks differently; it would still tie on the decoy.
- The sham's left side has 11 nodes against P_9's 9. It is AND-rooted and never fires on these families, but it is not an
  exact cost match.
- Not built: M3, M8, M10 on chasm streams, M15 beyond the counts above, and anything on Family C.

## 8. For review

A Family U sweep on fresh seeds would return this same null. A replacement target needs two more t=0 gates, both using the
law the learner actually acquires and the full normaliser: (G5) a Local8 gap remains after P_9, and (G6) P_9 plus census7
does not already reduce the descendant's left side. K shows such targets exist. A real family should draw many distinct
shapes that pass G1-G6, not one hand-picked pair.
