# GR05 AD-DF-04: Family V sweeps (exposed only)

Status: proposed evidence, AI-only, no reviewers. Exposed seeds, no fresh seed, no predictions freeze, nothing pushed.
Authorised by the owner's "Run the sweep" (2026-12-16). Protocol and primary endpoint were committed beforehand in
`GR05-AD-DF-04-FAMILY-V-DESIGN.md` section 6 (d415cf0a). Receipt: `receipts4/family-v-sweep-exposed-a001.json`.
Code: `sidecar/ad4/family_v_sweep.py`.

## 1. Result

1. **Second-generation laws help on unseen shapes.** Primary endpoint: A minus C on held-out T3 after 10 training shapes is
   **2.90 nodes per target, 95% interval 2.39 to 3.43** (27 histories; positive in all 27).
2. **Replay pays when there are many shapes.** Right after P_9 arrives, R2 is 3.13 nodes ahead of forward-only (2.69 to 3.58).
   After ten more Tier-2 tasks it is still 0.98 ahead (0.68 to 1.33).
3. **It depends on how the parent law is bracketed.** When P_9 is learned as `X & (U & V)`, no descendant is ever learned.

## 2. Arms A-E: held-out T3

30 histories. In 27, P_9 came from the Tier-1 task (below). In 3, natural background had already taught it (section 4).
Held-out shapes share no D0 with training shapes of the same history. Nodes saved per target:

| Training shapes | Descendant laws | A | B | C | D | E | A minus C (95%) | A minus C, novel targets |
|---|---|---|---|---|---|---|---|---|
| 5 | 3.9 | 2.16 | 0.39 | 0.39 | 2.12 | 0.39 | 1.77 (1.38, 2.16) | 1.48 (1.11, 1.87) |
| **10** | 6.7 | 3.29 | 0.39 | 0.39 | 3.25 | 0.39 | **2.90 (2.39, 3.43)** | 2.57 (2.01, 3.20) |
| 20 | 10.1 | 4.39 | 0.39 | 0.39 | 4.33 | 0.39 | 4.00 (3.50, 4.50) | 3.75 (3.17, 4.36) |

- B (P blocked in gap construction) and E (sham) acquired no descendant in any history, and they equal C.
- D (P withheld at invocation) keeps 99% of A's saving: the descendants work without their parent.
- The 0.39 floor comes from laws learned on natural background tasks. census7 saves 0.
- "Novel" targets are those whose own T2 would teach a law not already in the library (82% of targets at dose 10).
- **T3_bare: descendants add exactly 0 at every dose.** Learned laws fire only beside a context operand.
- **Natural targets: descendants add exactly 0.** There is no regression either: 3.12 nodes saved in every arm.
- Matcher calls on T3 rise from 1,796 (C) to 2,910 (A) at dose 10, +62%. On natural targets the rise is 0.5%.
- Unsound outputs: 0. All descendants are sound on all worlds.

## 3. Arms R0-R4

30 histories. Ten shapes, their ten decoys and natural tasks arrive before P_9; ten new shapes arrive after it.

| Arm | Woken | False | Missed | Laws at ep. 51 | T3 saved at ep. 51 | after 5 arrivals | after 10 | Wake + write, s |
|---|---|---|---|---|---|---|---|---|
| R0 forward only | 0 | 0 | 10 | 0 | 0.22 | 2.24 | 3.22 | 0 |
| R1 exhaustive | 20 | 10 | 0 | 7.7 | 3.35 | 3.88 | 4.20 | 0.64 |
| R2 exact index | 10 | 0 | 0 | 7.7 | 3.35 | 3.88 | 4.20 | 0.63 |
| R3 folded attention | 12.6 | 6.3 | 3.7 | 5.2 | 2.48 | 3.34 | 3.92 | 0.46 |
| R4 R3 with reread | 6.3 | 0 | 3.7 | 5.2 | 2.48 | 3.34 | 3.92 | 0.45 |

- **What replay buys is the earlier shapes, no more.** R0 after ten new shapes (3.22) is about level with R2 after replaying its
  ten (3.35). Forward-only matched R2's episode-51 level within ten arrivals in 15 of 30 histories.
- **R2 equals R1 in result in all 30 histories** with half the wakes. Their times do not differ measurably (R1 minus R2: 0.01 s,
  interval -0.01 to 0.02), because checking generalisations dominates and unlockable witnesses are the costly ones.
- **R3 is worse than R2 by 0.87 nodes** (0.59 to 1.16) at episode 51. Its lower time comes from missing 3.7 of 10 unlockable
  witnesses. R4 removes the false wakes but cannot recover the misses.
- The bank (32) never filled, so R1 and R2 were not tested under memory pressure. No natural task was ever blocked, so R2's zero
  false wakes is against decoys only.

## 4. The bracketing dependence

| Form of the learned parent | Source | Histories | Descendants after 20 shapes |
|---|---|---|---|
| `V & (U & X)` | Tier-1 task | 27 | 7 to 16 |
| `V & (U & X)` | natural background | 1 | 11 |
| `X & (U & V)` | natural background | 2 | **0** |
| `U & (V & X)` (literal P_9) | not learned here | - | gap open on about 1 of 60 shapes |

All are equally short and sound. Family V hides its gap between U and X, so only a parent that puts those two together exposes
it. I traced the two zero histories: P_9 fires on every T2, and Local8 then finds nothing. These three histories were set apart by
a rule fixed before the run. Including them, A minus C at dose 10 averages 2.74 over all 30.

This also bounds the main result. The family was built around the form Tier-1 teaches, so 27 of 27 reflects that match, not a
general tendency of the learner to build second-generation laws.

## 5. Proposed screens (unfrozen brief thresholds)

| Screen | Result |
|---|---|
| M2 zero unsound | pass |
| M4 second generation (A >= 80%, B 0%) | pass: 27/27 and 0; 28/30 counting background histories |
| M5 descendant utility, lower bound > 0.50 | pass: 2.39 on held-out shapes |
| M6 orphan universal survival >= 95% | pass: 99%. Conditional half untested (Family C) |
| M7 beats sham | pass |
| M13 value before key | pass: R1 and R2 above R0 in T3 at episode 51 |
| M14 key-tie separation | pass: R2 no false wake, none missed; R3 wakes decoys |
| M16 | keep replay (R2); drop R3 and R4 |

## 6. Limits

- Family V is a constructed stress family, about 1 in 400-500 random proposals. Descendants gave no benefit on natural tasks.
- One scaffold, one parent, one background length, one bank size.
- The sham never fires and costs slightly fewer matcher calls than P_9, so it is not an exact cost match.
- R3 is my reading of the brief's key formula.
- Not built: M3, M8, M10 on chasm streams, and Family C.

## 7. For review

Before any freeze, the bracketing dependence should be settled. Either make the learner indifferent to association (match and
build gaps on flattened AND/OR groups), or pre-register the parent form and report the rest as misses. The first attacks the
cause and may also lift the bare-target limit, since both come from fixed tree shape; that is a hypothesis, not tested here.
