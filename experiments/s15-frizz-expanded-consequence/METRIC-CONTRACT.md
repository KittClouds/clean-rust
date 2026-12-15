# Expanded consequence recorder — prospective, no DEV fits

The TRAIN-only 24-epoch final endpoints are frozen in FIT-SPECIFICATION-v01.
Report every declared head, never pick the best decoder post hoc. The linear
state baseline still needs a shared bilinear fact decoder to address variable
observable fact queries; it is not a wholly linear effect predictor. Costs and
distance receive both regression and ordinal/classification reporting.

## Consequence recorder

Effects: operator add/remove and actual successor add/remove separately. Report
micro precision/recall/F1, exact candidate effect sets, exact applicable root
effect sets, per-root averages, and supports. Report add/remove overlap and WAIT
operator no-op separately from timed WAIT actual changes. Threshold is fixed
logit zero, no threshold shopping.

Goal: goal-added, goal-removed and native BOOL goal-progressing separately;
BA, F1, precision/recall and all class supports. No invented native continuous
progress score. Derived initial-distance minus remaining-distance is labeled
derived and optional, not conflated with the native target.

Numeric: finite-only regression MAE, classification accuracy, macro recall,
ordinal absolute error, and confusion/support tables. Distance slices 0, 1–3,
4–6, 7–8; environment and policy costs distinct. Null certification is measured
with dead-end / policy-unreachable heads, never imputed as zero. Terminal is
distance zero. Unknown and illegal-successor cases remain unscored.

Ordering: unary utility, direct remaining-distance regression and discrete
expected distance are separate declared views. Certified legal-vs-legal strict
distance pairs; same-type/cross-type and WAIT-vs-progress separately. Ties excluded
from strict pair accuracy, with their own support. No inference-time comparator.

Counterfactuals: join canonical roots within each family, candidates by ID and
facts by tuple. Match only targets available on both sides. Report changed-label
accuracy/direction and unchanged-label stability separately for each field,
along with new/missing candidate IDs and applicability changes. Paired renderings
are nuisance controls, not independent samples. Seed family is the uncertainty
cluster. Stage metadata is diagnostic/sampler-only, never a model feature.

## Later decision recorder

Do not train a decision diagnostic until consequence fits and their fixed target
recorder are complete. Fit one unary consequence-field decoder on TRAIN-only
certified cost ordering, no selected-ID loss. Use the same decoder for all field
substitutions, with no DEV refits. Fixed observable legality composition and
public permissions on every path; unresolved competitors retained. Report
unrestricted and gold-selected-type diagnostic menus separately. Singleton
logged selection, nonempty optimal-set hits, MRR, top3/top5 and WAIT progress
have separate denominators. No evaluation of empty optimal sets as successes.

Oracle substitutions: all learned; gold effects; gold progress; gold distance/
cost; gold effects+progress; gold effects+distance/cost; all gold. Teachers are
diagnostic swaps only. Report decoder sensitivity/domain shift; this is not a
new deployable oracle. Reverse ablations are conditional on useful learned
ranking, with effect/progress/distance/cost/dead-end groups removed separately
without refitting. Freeze the detailed decoder ABI and dose on TRAIN predictions
before its first DEV ranking contact.

Readiness is a response vector: same-type consequence separability, family-held-
out ordering, WAIT progress and correct counterfactual movement. No aggregate
promotion or substrate ceiling. Protected evaluation remains unopened.

## Current execution boundary

Extraction and masked indexing are running. The prepared fit sequence waits for
complete hash-checked TRAIN/DEV caches, then runs all four baselines and the two
main schedules. Fitting completion is not scientific sealing. The full recorder,
oracle decoder, replay and lane seal must still be completed and verified.
