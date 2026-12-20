# AD-DF-02 predictions, frozen before any fresh population exists

Campaign `grimoire-gr05-autodidact-v01`, package AD-DF-02 (The Living Law). Status: proposed sidecar evidence, AI-only review.

## What was seen before this freeze
Exposed screens only, on stage base seed 9100 (histories seeds 9100/9110/9120/9130, test families 9600..9670):
`receipts2/au-census-exposed-a001.json`, `cond-screen-exposed-a001.json`, `dev-screen-exposed-a001..a003.json`,
`prediction-dryrun-exposed.json`. The thresholds below were set with those results in view. The fresh stage uses stage base
seed 4100 (histories 4100/4110/4120/4130, test families 4600..4670); none of those seeds has been generated or run.
Exposed and fresh seed sets are disjoint by construction. Nothing in the fresh stage may be tuned after the results.

## Design (unchanged by the fresh run)
Four-atom signed terms, tasks of exact size 8..12 (oracle exact to depth 12), histories of 120 tasks (sizes 8..10) in families
abs, dist, dem and mixed (abs, dist, dem, neutral); eight test families of 40 targets (abs, dist, dem, idem, comp, mislead,
neutral, repeat) at sizes 8..12. Experience channel: the learner's own bounded exact improver (semantic table to depth 6,
peephole replacement), every operation charged to acquisition; the oracle is evaluator-only. Gaps trigger acquisition,
checkpoints (30/60/120) only snapshot. Answers use the library only. Every generalised law passes packed universal
verification over its own variables plus an independent scalar recheck and random typed-substitution instances.

## Frozen predictions (receipt `check_predictions.py`, thresholds fixed)
- F1 experience is genuine: au-shape pooled minimal rate >= 0.25 and >= none + 0.15 in every history; whole-term rate <= 0.2 and au-shape >= 3x whole-term.
- F2 verification is necessary: zero wrong answers in every arm except au-unverified; au-unverified has wrong answers in every history.
- F3 census still dominates: census7 >= 0.9 pooled and above au-shape in every history; au-census within 0.02 of census7 (experience adds nothing on top of the census).
- F4 history-dependent capability: abs-history au-shape: abs family >= 0.5 and dist family <= 0.35; dist-history: dist family >= 0.6 and dem family <= 0.35.
- F5 exchange loses: dist-history on the dist family >= abs-history on the dist family + 0.4; dem-history on dem family >= dist-history on dem family + 0.4.
- F6 growth with experience: restored checkpoint 120 beats checkpoint 30 by >= 0.1 for dist, dem and mixed.
- F7 valid-irrelevant sham: pooled <= none + 0.2 and <= half the own-history rate in every history.
- F8 reset returns to the no-experience baseline (+-0.01).
- F9 recurrence gating (theta 2) lowers pooled rate versus theta 1 in >= 3 of 4 histories.
- F10 typed parameters do not beat shape-general in >= 3 of 4 histories.
- F11 matched cheap census (depth 6) matches or beats au-shape in >= 3 of 4 histories.
- F12 same-size random census subsets match or beat the own experience library in >= 2 of 4 histories.
- F13 no collapse at novel sizes 11..12 (within 0.15 of the all-size rate; census7 >= 0.85 there).
- F14 cost units differ: au-shape acquisition checks exceed census7 checks and its constructions are below census7 constructions in every history.
- F15 overlap: exact-term overlap <= 0.06 and class overlap <= 0.9 for every history/test pair.
- F16 bounded memo (depth-6 peephole, no library) has zero wrong answers and a pooled minimal rate in [0.8, 0.95].
- F17 conditional acquisition: au-cond >= au-shape + 0.05 in >= 3 of 4 histories with zero wrong answers.

Passing a prediction is not a claim of experience-driven development on its own; the comparators in F3, F11, F12 are
adverse predictions chosen because the earlier campaign found the census dominant.
