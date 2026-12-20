# GR05 AD-DF-04: natural-rate probe and Family W preflight (exposed only)

Status: proposed evidence, AI-only, no reviewers. Exposed seeds, no fresh seed, no freeze, nothing pushed. Run under the owner GO of
2026-12-16 (two-part probe). Stopped here: no A-E or R0-R4 arm was built.

The P* -> D* algebra, Family W and T_test are the reviewer's design. Every identity and every size in it was re-checked on all worlds.

| Law | Form | Size |
|---|---|---|
| P* | `X & (Y | (Z & (X | W))) -> X & (Y | Z)` | 9 -> 5 |
| D* | `!(U & V) & ((W & (K | !U)) | !V) -> !(V & (U | !W))` | 14 -> 7 |

## 1. Natural rate

Receipt: `receipts4/natural-rate-exposed-a001.json`. Same funnel and seed as the earlier search, extended to 6,000 barrier targets
(274,590 generated; 5,559 of the 6,000 are distinct). A hit needs census7 and Local8 stuck, then one added parent opening a gap.

| Learned parents | Background | Hits in the first 1,500 | Hits in 6,000 | Rate (95% interval) |
|---|---|---|---|---|
| 16 | 1,500 tasks, size 6-14 | 1 | 7 | 0.12% (0.05%, 0.24%) |
| 34 | + 6,000 tasks, size 6-14 | 1 | 7 | 0.12% (0.05%, 0.24%) |
| 66 | + 6,000 tasks, size 12-22 | 1 | 8 | **0.13% (0.06%, 0.26%)** |

- **The rate stays rare: about 1 in 750 barrier targets, 1 in 34,000 generated terms.** Four times as many parents added one hit.
  The earlier 1 in 1,500 lies inside the interval.
- All 66 laws and all 8 hits are exact on every world. P* is the parent in 4 of the 8 hits; its dual in none.
- **With the whole library active, a gap remains on 1 target in 6,000.** Of the 8 hits, the 66-law library takes 6 to the same final
  size by rewriting alone, leaves a gap on 1, and on 1 another law fires first and blocks the route (20 nodes against 16).
- Intervals treat targets as independent, which is slightly optimistic given the repeats.

## 2. Family W preflight (constructed, not natural prevalence)

Receipt: `receipts4/family-w-preflight-exposed-a001.json`. 300 instances per tier, duals included, with random names, operand order and
bracketing. Renamings are one canonical task, so distinct shapes are given.

| Tier | Distinct shapes | Pass | Main result |
|---|---|---|---|
| 1, atomic P* and dual | 2 | 100/100 | one task teaches P* every time |
| 1, varied fillers | 54 | 134/200 | one task teaches P* on 18 of 27 filler shapes |
| 2, full D x E grid | 200 | 97/300 | 64 distinct shapes pass |
| 3, T_test as specified, and dual | 2 | 100/100 | census7, Local8, P* all 0; D* saves 11 |
| 3, varied fillers | 108 | 92/200 | same gates |

**Tier-2.** P* fires and opens a gap on 300/300; all 203 failures are fillers census7 or Local8 can already shorten. Passing fillers
are D in {x, x&y, x&!y, x|y} with any E except `!x|!y` and `!x&!y`. Negated D fails because it meets `| !A` and De Morgan applies.

**The learner records the sub-group, not the whole tree.** From the gap it learns D* itself, so T_test needs no outer `A &`.

| Passing Tier-2 instances (97) | Count |
|---|---|
| Learns D* or its dual | 72 |
| Learns a 16-node special case, always when D = `x|y` | 25 |
| Learns anything without P*, or with P* blocked in gap construction | 0 |

The special case is sound but worth 0 on T_test: the learner does not see `x|y` as one operand once `|` is flattened.

**Small streams** (`receipts4/family-w-streams-exposed-a001.json`, 100 repeats, atomic P* excluded, one polarity only):

| Tasks in the stream | Learns P* from Tier-1 | Learns D* from Tier-2 | Solves T_test |
|---|---|---|---|
| 1 | 71% | 76% | 76% |
| 2 | 87% | 94% | 94% |
| 3 | 98% | 100% | 100% |

P* and D* do nothing for their duals; each polarity must be learned.

## 3. A caveat for the arms: D* can be reached without P*

Receipt: `receipts4/family-w-confound-exposed-a001.json`. Two small laws that natural tasks teach compose into D*:

- L*: `!(a&b) & (c|!a) -> !(a & (b|!c))`, 9 -> 7
- M*: `a | !(b & (c|!a)) -> a | !b`, 9 -> 4

Census7, L* and M* (with their duals) reduce D*'s left side from 14 to 7. This is how the original natural hit disappears under the
16-law library: 21 -> 9 with no gap and no D*. So D* is new relative to census7 and P*, but not relative to every learned library.

- With L* known, T_test is no longer a barrier (22 -> 18, then a Local8 gap of 7), and a learner holding P* and L* learns M* from
  Tier-2, not D*.
- In the sweep's natural background (60 tasks, 30 histories) some law already shortens T_test or its dual in **4 of 30** histories. None
  touch Tier-2 or P*. At 240 tasks it is 9 of 30, and 5 of 30 for Tier-2 and for P*.

Family U failed on a stronger form of this problem. Here the mechanism is intact in most histories, but the gates must be applied to each
history's own library, not only to census7.

## 4. For review before any arm is built

1. **Gate per history.** Evaluate the Tier-2 and Tier-3 barriers against census7 plus that history's background laws. Keep the 60-task
   background. Report contaminated histories separately, under a rule fixed beforehand.
2. **Name the endpoint by effect.** Count descendants by lineage and by savings, not by matching D*, since learners can reach the same
   result through L* and M*.
3. **Expect a near-deterministic result on clean histories.** With P* known and three Tier-2 tasks, D* was learned 100 times in 100. A-E
   would mainly confirm the mechanism. The informative parts are varied fillers, contaminated histories, and R0-R4 timing.
4. **The family is narrow.** 64 canonical Tier-2 shapes lead to one descendant and its dual, so held-out shapes test filler
   generalisation, not new second-generation laws. The other natural parents could supply more.
5. The natural rate and Family W answer different questions, and no result from one should be quoted for the other.

Not checked: whether 11 is the true minimum size of T_test (only that nothing of size 8 or less exists).
