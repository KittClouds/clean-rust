# GR05 AD-DF-04: Family W arms, protocol (exposed calibration)

Committed before the scored runs. Exposed seeds only (block 30000-30999). Not a freeze: no prediction is recorded here.
Family W is a constructed curriculum. No number from it is a natural rate; that rate (about 0.13% of barrier targets) has its own receipt.
Harness: `sidecar/ad4/arms_w.py`.

## Material

- Background: 60 natural tasks per history. No law is ever stripped from it.
- Parent stage: 3 varied Tier-1 tasks per polarity; the atomic task is excluded. Every law learned here counts as a parent.
- Descendant stage: Tier-2 tasks from all passing fillers, `D = x|y` included, alternating polarity.
- Targets per history: 20 varied Tier-3 targets (fillers with negated or mixed U, V excluded, as they fail the census7 gate), T_test and its
  dual, 10 Tier-2 tasks with unseen filler pairs, and 60 natural terms shared by all histories.
- Every instance has random names, operand order and bracketing.

## Strata, fixed before scoring

A history is **contaminated** if its background library, before any Family W task, shortens any of: P* or its dual, any Tier-2 task used in that
history, T_test or its dual, any of its varied Tier-3 targets. Otherwise it is **clean**. Nothing is discarded. The strata are never pooled.

## Sweeps

| Sweep | Histories | Seeds | Arms |
|---|---|---|---|
| fork (M11, M12) | 100 | 30000-30099 | A full; B parents kept but barred from gap construction; C descendants removed; D parents removed after learning; E parents replaced by a sham that never fires |
| replay (M13-M16) | 60 | 30110-30169 | R0 none; R1 all; R2 exact key; R3 folded descriptor; R4 R3 plus reread |
| quota (M8) | 30 | 30170-30199 | frequency, hybrid (one slot in four for nodes saved per firing), total nodes saved, unlimited |
| router (M9, M10) | 10 | 30200-30209 | always, root-indexed, bit-plane routed |

- Fork doses: 1, 2, 3 and 5 Tier-2 tasks per polarity.
- Replay: 49 tasks with 1 or 3 blocked Tier-2 witnesses per polarity and as many decoys; parents arrive at episode 50; five more Tier-2 pairs follow.
  The parent stage is the same in every arm, so R0 measures what is lost without replay.
- Quota and router: streams of 600 tasks with 2%, 5% or 15% Family W tasks (half Tier-1, half Tier-2). Budgets of 8, 6 and 4 laws.

## Scoring

- The unit is the history. Intervals are 95% paired bootstrap over histories, uncorrected for multiple comparisons.
- Endpoint: nodes saved on T_test and on varied Tier-3 targets. An answer failing the evaluator scores 0 and is counted as unsound.
- A descendant is a law whose gap used a parent, directly or through another descendant. The name D* is reported, never scored.
- Arm D also checks that every descendant is true on all worlds without its parent (`IS_DERIVED = 0`).
- Replay bills index writes, selection, rereads, verifier checks, lookups, matches and wall seconds. R3 sets its budget from R2's count, so it pays
  for both indexes. A false wake is a woken witness no new parent rewrites; a miss is an unwoken one that a parent does.
- Router bills seconds to serve 200 tasks at the stream's prevalence, against census7 alone, census7 + Local8, and a library learned offline from
  natural tasks with the same number of Local8 lookups. Tail and natural tasks are scored separately.

## Changes made during smoke tests (seeds 30900-30949, results not kept)

- The replay bank first kept only residuals with more than 4 essential atoms. Tier-2 tasks have fewer, so none were banked. The rule is now: no gap
  found, and the residual has more than 8 nodes (Local8 certifies anything smaller).
- Budget 6 was added because libraries hold about 8 laws, so a budget of 8 rarely binds.
- The R2 key was tested on 112,980 law and term pairs: 3,040 real matches, none missed.

## Known limits

- T_test: no form of size 8 or less exists. Whether 9 or 10 is reachable is unverified, so 11 is not called optimal.
- Some seeds were used by earlier exposed sweeps. Nothing here is confirmatory.
