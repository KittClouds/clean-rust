# ROB-02A H6 Addendum v01: Responsibility ablation and interaction

Status: post-run analysis, written and frozen before its script is executed. It does not change the operator (`analysis/rob02a_operator.py`, SHA-256 c84d4521…136f), the instrument, the annotations or any earlier raw output. The preregistration (Section 2, H6) asked for "an interaction term, reported as an observation". The ablation was not part of the original run. It is added here after the main audit run, so its results are post-hoc observations and are labelled that way.

## Question

H6: are the responsibilities of the full operator complementary (jointly more useful than the sum of their separate contributions) or additive or redundant?

## Responsibilities

The four responsibilities named in the preregistration (Section 1):

| Code | Responsibility | Checks switched off when it is ablated |
|---|---|---|
| P | predicate | unsupported-predicate check; predicate-mismatch check. The witness predicate is ignored and the query predicate's signature is used. |
| O | ordered binding | order-unknown check; directional matching becomes symmetric (operand order ignored, so reversed witnesses bear). |
| S | scope | sigma, granularity and time checks; revision-ambiguity step. |
| E | evidence | polarity (all witnesses treated as asserted); hypothetical-modality check; provenance (rho) checks; authority (canonical validator) check. |

Always on, in every subset: entity presence (B-level bearing), and the repeated-variable consistency check.

## Subsets and metrics

- All 16 subsets of {P, O, S, E} are evaluated. The full subset {P,O,S,E} must reproduce the frozen operator's states exactly on every witness; this is checked and reported. The empty subset is the baseline.
- Per subset, on dev and audit: bearing precision, recall and F1 against the strong label (as in Experiment A), and exact six-state-plus-reason match against the reference.
- Primary measure V = bearing F1 on audit. Dev is a replication.

## Interaction terms (computed from the 16 subset values)

- Leave-one-out drop: D_i = V(full) − V(full without i).
- Single contribution: c_i = V({i}) − V(∅).
- Additive prediction: V(∅) + Σ c_i.
- Interaction term: I = V(full) − V(∅) − Σ c_i. I > 0 is complementarity (synergy). I < 0 is redundancy. I ≈ 0 is additivity. Read against a tolerance: |I| below 0.02 F1 is reported as "no interaction beyond noise". This tolerance is a reporting convention, not a significance test, and it is stated before the run.
- Pairwise interactions I_ij = V({i,j}) − V({i}) − V({j}) + V(∅), reported for all six pairs.

## Disclosures fixed in advance

1. The instrument's hard negatives each differ from their reference in a single construction field, so ablating a responsibility removes exactly the checks that separate its matching negatives. Interactions are therefore partly constructed. A near-additive result is expected by design and is not evidence of independence in real retrieval.
2. The ablated operators are reimplementations for analysis, not a new operator. They are verified against the frozen operator at the full subset. Any mismatch at the full subset invalidates the ablation outputs and is reported.
3. Bearing F1 depends on the relevance definition used in Experiment A (verify queries count any compatible state; find queries count relevant strong states for an answering binding).
4. The natural annotated panel (33 witnesses) is reported for completeness only. It is too small for interaction estimates.
5. Single author; AI-only review. The ablation was designed by the same author who wrote the operator and labels.

## Amendment after the first output (disclosed, not a change of the pre-specified test)

The first run produced the F1-based interaction (I = +0.303 on audit and dev). Inspection shows this is a property of the F1 metric, not evidence about the responsibilities. With no false negatives (FN = 0, recall = 1), F1 = 2TP / (2TP + FP), a convex function of the false-bearing count FP. Reducing FP therefore gains more per error as FP falls, and the F1 "interaction" is curvature of the metric. Measured on the linear error count, the same subsets give a near-additive result (false-bearing J = −8 of 340 errors; sub-additive by 8, from overlap between responsibilities). The F1 interaction is therefore reported, but it is not used as the H6 measure.

The count-scale checks were added after seeing that output: error-count gains, count-scale J, pairwise J and a minimal-enabling-subset tally. They are reported as secondary, and their decision rule was fixed only after the first output. The state-accuracy interaction (I = +0.046) was pre-specified and is reported as is.

Results of the count-scale checks (audit; dev identical in every count):

- Hard-negative false bearing: J = −8 (sub-additive by 8). No super-additivity.
- State errors: J = +56. The S×E pairwise term is +48 (witnesses of type `different_revision_disagreement`, which need scope and evidence together). The remaining +8 come from 8 `explicit_denial` witnesses that need three or four responsibilities. Every other pair is additive (pairwise J = 0).
- The S×E joint requirement is a logical conjunction in the frozen contract: revision ambiguity applies only when a binding has different revisions and opposite polarity. Each responsibility alone cannot produce it. This is a consequence of the rule's definition, not an empirical finding about retrieval.

Verdict on H6 (fixed here after the outputs): H6 is not established as a general claim of complementarity. The one super-additive effect is structural (a conjunctive revision rule), and it occurs on two construction types (48 and 8 witnesses). On false bearing the four responsibilities are additive within overlap. The headline F1 interaction is a metric artefact. Dev and audit give identical error counts in every subset. This is likely because the instrument generator builds both splits from the same templates; it is not checked beyond the counts.
