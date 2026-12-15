# SSA-CB-01 Path B — estimand and design review v01

**Disposition:** Recommend a prospective finite-suite redesign for owner and
Chief review. This is preparation only. It does not activate SSA-CB-01, release
the fit lock, authorize SSA-D09, construct a corpus, or authorize evaluation
contact.

**Scope:** Reconcile the current TRUSTS-only, four-cell binding objective with
the catalogue review; define a defensible target and candidate decision rule;
run design-only operating-characteristic sensitivity. No corpus rows,
references, predictions, evaluation inputs, or model outputs were read or
created. No fitting or evaluation occurred.

## Decision

Use **Track A: bounded direct-assertion binding**. The target is whether the
specified adaptation package improves exact ordered-role recovery over a
newly trained matched frozen control on a fixed, independently adjudicated
suite of compatible construction operations.

The estimand is the performance difference on that named finite suite. It is
not an estimate over English constructions generally. Keep proposition
acquisition under quotation, report, belief, relative-clause embedding, and
other assertion operators as **Track B**, a separate future objective.

Do not retain the v03 claim of 24 independent held-out construction families.
The catalogue review did not substantiate that population. Equally, this review
does not claim that no defensible 24-class taxonomy could ever be established.
Chief's independent taxonomy and semantic adjudication remain required before
corpus construction.

## Operational unit and four-cell contract

The scoring unit is one commuting square, not one sentence. Each square has
four direct positive assertions and one ordered target:

| Cell | Example | Target |
|---|---|---|
| Active, forward | Kavi trusts Neris. | `TRUSTS(Kavi, Neris)` |
| Passive, forward | Neris is trusted by Kavi. | `TRUSTS(Kavi, Neris)` |
| Active, reversed | Neris trusts Kavi. | `TRUSTS(Neris, Kavi)` |
| Passive, reversed | Kavi is trusted by Neris. | `TRUSTS(Neris, Kavi)` |

A square is exact only if all four typed ordered propositions are correct.
Voice change must preserve the ordered proposition; participant reversal must
swap its arguments. A row-level average cannot substitute for this primary
endpoint.

Only construction classes for which independent adjudicators verify all four
cells as grammatical, direct assertions with the intended truth conditions
may enter Track A. Clefts, pseudo-clefts, topicalization, and relative
constructions remain candidates, not accepted families. Focus, presupposition,
filler-gap structure, embedding, and assertion status can change the task.
Sentence wrappers, names, punctuation, tense, adverbs, and mere focus-position
variants do not count as independent operation classes. The catalogue's
linguistic sources describe candidate phenomena; they do not adjudicate these
synthetic TRUSTS contrasts or establish an independent class count.

At least **four** independently adjudicated held-out operation classes are a
recommended minimum for using the phrase *construction-transfer result* and
for applying the proposed operation-breadth gate. This is a prospective
interpretation boundary, not a historical rule. With fewer classes, the
experiment could report exact results for that finite challenge suite, but
must call it a bounded case study and must not make a broad transfer claim. If
the taxonomy cannot supply the required classes without semantic padding,
stop or obtain a new owner-approved estimand; do not manufacture classes.

## Proposed finite-suite estimand

For held-out operation class `o` and fixed seed `s`, let `p[a,o,s]` be the
fraction of the pre-frozen commuting squares scored exactly for arm `a`.
Define:

```text
delta[o,s] = p[LoRA,o,s] - p[frozen-control,o,s]
Delta[s]   = equal-weight mean over the fixed held-out operation classes
Delta      = equal-weight mean of Delta[seed 101] and Delta[seed 211]
```

Every operation class and seed receives equal weight; do not weight by the
number of sentences, rows, or renderings. Report `Delta`, both `Delta[s]`
values, every `delta[o,s]`, and all per-operation square counts. Predictions
for the two arms are paired on the same frozen squares.

Operations are a **fixed finite suite**, not a random sample from a defined
population of grammatical constructions. Therefore do not apply the old
family-bootstrap confidence-interval gate or present a p-value as uncertainty
over English constructions. The exact finite-suite difference is the primary
estimand. Report sensitivity across the predeclared world and name-pair
panels, but label those panels as diagnostics, not independent replications.
If the owner instead wants inference to a world/name generator population,
that is a different estimand and its sampling frame and crossed-cluster
analysis must be registered before any corpus or fitting.

For comparability with the prepared resource design, the sensitivity study
uses 8 worlds × 4 name pairs = 32 squares per operation. These are planning
values only. Chief and the owner must set the actual support after taxonomy
adjudication. Evaluation names must be unique across operation clusters and
disjoint from training names. The owner-reviewed 64-token ceiling remains
exact: audit TRAIN and evaluation lengths with the frozen tokenizer, disable
truncation, and fail the freeze for any overlength example.

## Candidate decision rule for prospective review

Retain **+15 percentage points** as a candidate minimum worthwhile finite-
suite difference, not as an active threshold. This preserves the proposed
effect size while changing the estimand prospectively. The candidate success
gate is conjunctive:

1. `Delta >= +0.15`.
2. `Delta[101] > 0` and `Delta[211] > 0`, reported separately.
3. At least `ceil(0.75 × K)` of the `K` held-out operation classes have
   positive `delta[o]`, where `delta[o]` averages the two fixed-seed effects.
4. At least 3 of 4 predeclared name-pair panels and 3 of 4 predeclared
   two-world panels have positive average paired effects. Panel construction
   and assignments are frozen in advance; panels are robustness checks, not
   independent inferential units.
5. No more than a 5-point drop from the matched control on the predeclared
   familiar canonical construction retention endpoint, for either seed.
6. Unsupported/malformed output rate does not increase versus the matched
   control under the same fixed denominator and aggregation.

The breadth rule counts only independently adjudicated operation classes;
classes that share the same defining operation must be grouped before the
class count is frozen. The panel requirements are a proposed robustness gate,
not an uncertainty estimate; the 3-of-4 cutoffs are intentionally left for
owner review because panel partitioning is a design choice.

These values are proposed for owner decision, not approved. A finite-suite
decision rule is a practical threshold, not a significance test. The `+15`
criterion is intentionally demanding at its boundary; an observed result
below it can be inconclusive about smaller benefits.

## Design-only sensitivity

`path_b_design_sensitivity_v01.py` simulates a hypothetical paired binary
square-exactness outcome. It uses a Beta(6,12) control baseline, crossed
world/name probability shifts, two fixed-seed shifts, 75% shared case-level
outcome uniforms, and operation-effect scenarios centered at 0, +15, +20, or
one operation at +40 points. It evaluates `K=2,3,4,6,8`, 8 worlds and 4 name
pairs per operation, with 5,000 replicates per condition (seed
`20261019`). These invented assumptions are **not** empirical performance,
power, a model estimate, or a confidence interval.

Selected candidate-gate pass rates:

| Held-out operations | Null | Distributed +15 pp | Distributed +20 pp | One operation +40 pp |
|---:|---:|---:|---:|---:|
| 2 | 0/5000 | 47.08% | 76.68% | 41.66% |
| 4 | 0/5000 | 48.50% | 85.34% | 2.56% |
| 8 | 0/5000 | 51.68% | 94.22% | 0/5000 |

The +15-point condition passes only about half the time because the true
hypothetical effect equals the decision threshold. That is a sensitivity
warning, not a flaw in a significance test. The concentrated-effect scenario
shows why very small `K` is a poor basis for a transfer claim: with two
operations the one-operation benefit sometimes passes the noisy breadth gate;
the candidate rule is more discriminating at four or more operations under
these assumptions. Zero null passes in 5,000 simulations means zero observed
in this run, not a true zero false-pass probability.

The simulation supports the proposed four-operation *claim boundary* and
highlights the threshold's tradeoff; it does not prove that four is sufficient
for all taxonomies or outcome distributions. The reported pass rates include
the world/name-panel gate. Re-run if the owner changes any gate or support
design, before any corpus construction.

## Gates and disposition

- **Taxonomy:** Chief independently adjudicates grammaticality, role mapping,
  assertion status, semantic equivalence, shared-operation grouping, and
  held-out assignment. This local review is not that adjudication.
- **Estimand/rule:** owner decides whether to approve this finite-suite target,
  four-class claim boundary, candidate thresholds, support, and sensitivity
  assumptions.
- **Registration:** Chief/Library freezes the taxonomy, splits, names,
  references, scorer, analysis, tokenizer contract, and manifests before any
  fit or evaluation contact.
- **Training:** remains unauthorized until all approvals and experiment-
  specific release gates are satisfied. No operational promotion follows from
  a diagnostic win.

SSA-CB-01 v03 and all earlier evidence remain unchanged. SSA-CB-01 remains
proposed; SSA-D09 remains unauthorized; no corpus was emitted and no fit or
evaluation was run. The earlier catalogue review receipt and failed attempts
are preserved.

## Reproduction

From this directory:

```powershell
py -m unittest discover -v
py path_b_design_sensitivity_v01.py --replicates 5000 --seed 20261019
```

The simulation output is
`PATH-B-DESIGN-SENSITIVITY-RESULTS-v01.json`. The code, tests, and output
hashes are recorded in the adjacent review receipt.
