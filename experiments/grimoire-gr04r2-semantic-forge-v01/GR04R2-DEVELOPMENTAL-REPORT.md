# GR-04R2 Rung V: the developmental forge

Status: development evidence, `ai_only`, authority `proposed`. Nothing here is promoted, identified as true, or
carried into environment C. Predictions are in `PREDICTIONS-PA-5.md` (frozen at `7c6ec6e9`, amended at `42842fca`).

## Scoreboard against the frozen predictions

| # | Claim | Result |
|---|---|---|
| 1 | Composed H/F time below 1 | Met. Pooled 0.80 (run 1 0.81; run 2 0.80) |
| 2 | Composed H/M below 1, not below H/F | Met. Pooled 0.90, interval [0.77, 1.01] |
| 3 | H answers more correctly than F (+1.0) and than M (+0.5) | Met on both runs. Pooled +3.3 over F, +1.4 over M |
| 4 | Representation alone: W/F below 1 | Met on both runs. Pooled 0.78 |
| 5 | b, familiar, compositions: H/F within 0.96 to 1.06 | Met. b 1.01, familiar 1.01, compositions 1.00 |
| 6 | R stays the better economy (H/R at or above 1.00) | Met. H/R b 1.25, composed pooled 1.06 |
| 7 | H's wrong count within 1.0 per 192 of F's on every set | **Refuted on b** (+1.2 more wrong). Pooled composed met (−0.8, fewer wrong) |
| 8 | `exact` answers equal library-free | Met. Same correct and wrong counts on b, composed and composed2 |
| 9 | Prior ∪ learned answers at least as many correct as either kept learner | Met. n=48: 117.0 vs 107.0/108.8; n=192: 149.6 vs 141.0/144.0 |
| 10 | scratch-nest within 10% of scratch-flat at n≥24 | Met. Gaps +1.4%, +4.9%, −0.6%, +9.2% (at n=192, the closest to the limit) |
| 11 | Union has more correct, more wrong and more definitions than each kept learner; kept-hier within 5 of kept-flat | **Partly refuted.** Correct, definitions and kept-hier gap all met; union has 17.0 wrong against kept-hier's 17.5 (kept-flat 14.0) |
| 12 | Revising on the new history alone forgets more than 10 per episode | Met. revise-flat lost 41.6 per episode on average; revise-hier 27.1 |
| 13 | Preferred learner within 15 correct of supplied at the last episode | Met. 147 against 158 (gap 11) |

Tally: 11 met, 1 refuted (7 on b), 1 partly refuted (11). Two more things the reader should know:
prediction 7 was written as a two-sided band; its intent, no more wrong answers, is refuted on b; and the
composed `exact` and identification rows are reported as measured, not as predicted claims.

## Evidence and what it does not show

**Acquisition (screening on exposed histories, `receipts/dv-screen-a004`, five B histories, development only).**
Flat prequential selection takes 1.27 s per history, 44.4 definitions, 14,586 bits. Hierarchical coding of the same
pool takes 14,502 bits, a saving under 1%. Pass II adds 0.31 s and about five definitions, and contains every
flat candidate. Scratch selection takes 0.60 s. Each rewrite surfaces 47 to 119 templates the flat pruning
discarded, and every extracted candidate lies inside the flat containment closure (0 outside, all histories).
Parameter counts: no definitions with five or more parameters were selected.

**Developmental learning curves (fresh stream of 302 history programs, `receipts/dv-fresh-grow-a001`, mean of five).**
Prior knowledge raises correct library answers from 104 to 150 at n=192 (union), and learning on top of it adds
about 45 correct answers beyond the prior alone. Holding the prior during selection (`kept-flat`, `kept-hier`) is
worse than the union (141 and 144), so joint selection gives no synergy. Hierarchical coding barely changes
learning from scratch (scratch-nest 113.8 against scratch-flat 104.2 at n=192; within 10% at every n≥24).

**Episodes (two orders, four episodes).** Union reaches 185 correct, 17 wrong and 123 definitions; it loses 0 to 1.5
previously correct answers per episode and gains 5 to 44 per episode. Revising on each new history alone forgets
18 to 46 per episode (revise-hier 27.1 on average, revise-flat 41.6). Kept-hier stays within 1.5 correct of kept-flat.

**Learning from its own answers (fresh, episode 4).** Supplied programs: 158 correct, 14 wrong on the stream.
Preferred answers: 147 correct, 18 wrong, having learned 20 wrong programs. Unrefuted (not yet refuted by the
competitor check): 176 correct, 18 wrong, learned 1 wrong. Identified only: 158 correct, 19 wrong, learned 0 wrong
but only 121 learned programs. The preferred learner stays between 15 and 23 wrong on its own tasks in every episode and
learns those wrong programs each time (it does not recover from them), which is the epistemic bias the directive asked about. Identified provenance is the only class
that never learned a wrong program, and it does not lose correct answers against supplied.

**Composed tasks (the only place hierarchy shows a timing signal).** Pooled over 384 fresh composed tasks, H/F is
0.80 and W/F is 0.78; M/F, the flat size control, is 0.89. Roughly half the composed gain is explained by the number of
definitions, and the rest by which definitions the hierarchical code keeps (H/M 0.90). Because W changes the
selection through the description-length price, W is not a pure representation change; the interval on H/M touches 1.
Ordinary b tasks show no gain (H/F 1.01) and compositions show none (1.00).

**Identification** (per 192): b 121 identified of 164 single library-free answers; composed pooled 129; composed2
120; compositions 102; familiar 174. Identification is reported as the certificate contract allows; passing the
competitor check is not identification.

## Correctness, controls and epistemic limits

- Unit tests (`cargo test --release -p grimoire-forge`): 39 passed, 0 failed across 9 test files, run on the
  rung V code before this report (`receipts/dv-binary.sha256`).
- Hierarchy controls (`tests/hierarchy.rs`): 300 random histories, 11,625 candidates, none outside the flat closure.
  Cycles, missing dependencies, excessive growth, bad substitution, stale revisions and identity collisions are refused
  or detected. Encoded length is asserted equal to the computed description length.
- A defect is recorded, not fixed: one five-parameter definition `or(Q(p0,p1),Q(p1,p2),R(p3,p4))` made `revise-hier`
  spend 19.05 M ops in episode 4 on the fresh stream (about 11.7 times the rest; 1.65 M without it;
  `receipts/dv-probe-a001`). Description length underprices invoking wide definitions.
- Overlap: no fresh task is identical to any scoring or earlier evaluation task. The familiar and compositions sets
  share 78 and 43 hidden programs with their scoring sets, close to rung III (69, 34) and rung IV (71, 41): structural
  overlap of the A generator, not new exposure. Test: `tests/overlap.rs`.
- Epistemic: knowledge learned from preferred answers carries its provenance in the record. No repeated-reuse
  amplification was tested beyond the five episodes; the competitor check is incomplete and remains a known limit.

## Economics (cost reported separately, as directed)

| Quantity | Value |
|---|---|
| Stored definition-body size | not reported separately this rung |
| Hierarchical encoding length | 14,502 bits against 14,586 flat (B development) |
| Fully expanded primitive cost | equal by construction; expansion identity asserted in `nest()` |
| Dependency depth | mostly 1; up to 2 in some nested encodings |
| Expansion and certificate expenditure | not separately timed this rung (open) |
| Acquisition time per history | flat 1.27 s; nest 2.37 s; Pass II +0.31 s; scratch 0.60 s; each 5.69 s |
| Peak working set (acquisition, one history per process) | 146 to 153 MB (`receipts/dv-memory-a001.json`) |
| Native time over library-free, composed, pooled, first preference | F 0.40, H 0.32, W 0.31, M 0.35, R 0.30 (R is the fastest; H/F 0.80, H/R 1.06) |
| Lifecycle break-even | not computed |

Timing ratios are time over library-free search per task, geometric mean, and the intervals resample task families and histories.

## Surviving organs, and what does not survive

- Survives as development evidence: the disjoint-cover pricing and nested encoder (exact and checked), Pass II
  as an acquisition option for composed tasks (H/F 0.80, interval touching 1), and union retention as the
  acquisition substrate (no interference; prior ∪ learned beats either kept learner).
- Does not survive as a claim: that hierarchy improves ordinary tasks, that holding prior knowledge helps the learner
  beyond the union, that preferred answers are as reliable as supplied ones, and that the composed gain is representation
  alone.

## Remaining headroom

1. Price wide definitions by their invocation cost (fixes the 11.7-times blow-up).
2. Time expansion and certificate expenditure separately; report lifecycle break-even.
3. Test whether the composed gain survives when the size control is matched more finely than one definition.
4. B to A cross-environment development (screening showed no change; not run on fresh data).
5. Pass III was not justified: Pass II already contains everything Pass III produced on the screening histories.

## Recommended disposition before environment C

Do not build or score environment C yet. Keep the two-pass hierarchical organ as development evidence for composed
tasks only. Fix the invocation pricing and rerun the composed and learner comparisons on new seeds, with the
declared composed size (192 each) from the start. No promotion, no terminal qualification, no push, merge or tag.
