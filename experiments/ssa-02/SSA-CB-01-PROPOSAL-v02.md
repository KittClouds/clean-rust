# SSA-CB-01: Proposed Plasticity Circuit Breaker

**Status:** PROPOSED — owner approval and Chief/Library registration pending  
**Effective date:** None  
**Supersedes:** Proposal draft v01 for discussion only; v01 remains unchanged  
**Scope:** One prospective SSA encoder-plasticity experiment; no retroactive effect

This is a policy proposal, not an experiment authorization. It does not
retroactively define a trigger for SSA-D02 through SSA-D08-B, authorize SSA-D09,
permit qualification or protected-evaluation contact, or grant operational
authority. D07 and D08-B remain unchanged and retain their development-only
interpretation boundaries.

## Rationale and evidence boundary

The D02–D08-B development record shows persistent, bounded construction-transfer
weakness after distinct frozen-readout and supervision interventions. D07's best
new-name/held-out-construction result was 4/32 complete squares per
high-diversity seed. In D08-B's new-construction/new-name primary stratum, frozen
D07 scored 23/128 and 32/128 squares, the matched role-neutral readout scored
30/128 and 28/128, and predicate anchoring scored 15/128 and 17/128. Predicate
anchoring fit its 64 training rows exactly but did not transfer to the primary
stratum.

These locally stipulated synthetic diagnostics justify considering one bounded
plasticity experiment. They do not show that the encoder lacks role information,
that adaptation will succeed, or that the results qualify natural-language
understanding. The proposed criteria below are prospective decision choices,
not thresholds derived from or applied to the predecessor results.

## Two independent decisions

### Eligibility to experiment

If the program owner approves this policy and Chief/Library register it, the
completed development record is sufficient to consider one bounded,
matched encoder-adaptation experiment. Eligibility permits a test; it is not a
prediction of success or a promotion decision.

### Success or promotion

Success must satisfy the predeclared criteria in the experiment-specific freeze.
No experimental result alone grants operational authority. A failed or
inconclusive result closes this specific experiment and does not automatically
authorize further adaptation, wider unfreezing, a larger backbone, or an
additional evaluation panel.

## Proposed experiment design

### Matched comparison

- Compare one limited encoder-adaptation treatment with one newly trained
  frozen-encoder control.
- Both arms must use the exact same newly prepared teaching examples, labels,
  span interface, role-binding objective, example exposure, data order, batch
  schedule, optimizer-step budget, and selected endpoint. The control must not
  be the historical D07 checkpoint.
- Both arms use the same initial encoder weights and the same readout
  architecture; matched readout initialization is paired by seed. The treatment
  differs by the prospectively specified encoder parameters that are trainable.
  Report trainable parameter counts and all deviations from matching.
- No hyperparameter, checkpoint, threshold, or procedure selection may use the
  evaluation population. No post-evaluation repair or additional training.

### Teaching support

- At least **24 independent construction families**, with at least **8 semantic
  worlds per family** (at least 192 family-world combinations before the
  commuting-square realizations).
- Use balanced active-forward, active-reversed, passive-forward, and
  passive-reversed teaching realizations where supported by the semantic
  contract. Freeze exact counts, names, labels, family definitions, and split
  before fitting.
- The 24-by-8 support is a proposed design floor, not evidence that this is an
  optimal or universally sufficient sample size. Family and world overlap,
  lexical/name support, and the final usable counts must be audited and
  receipted before fit.

### Evaluation population

- At least **16 held-out construction families**, crossed with names unseen in
  the teaching population. Construction families, not individual sentence
  rows, are the principal independent units.
- Freeze the exact number of unseen names/name panels and their assignment
  before fitting; this proposal does not invent that missing count.
- Separately freeze a familiar-construction retention panel with held-out
  semantic worlds and no training sentence reuse. This panel measures the
  proposed familiar-construction regression guard.
- Freeze family/name disjointness, semantic reference construction, scorer,
  paired analysis code, and output contract before training. Reference meanings
  must be established independently of model predictions.

## Proposed numerical decision criteria

These are proposed starting values for owner approval; none is currently
registered or active.

| Criterion | Proposed requirement |
|---|---|
| Training support | At least 24 independent construction families × 8 semantic worlds per family |
| Fresh transfer evaluation | At least 16 held-out construction families crossed with unseen names |
| Primary success | At least **+15 percentage points** complete-square accuracy over the newly trained matched frozen control |
| Seed consistency | Paired improvement is positive in **both** prespecified seeds |
| Uncertainty | Family-clustered 95% confidence interval for paired improvement excludes zero |
| Familiar-construction retention | No more than **5 percentage points** regression versus matched control |
| Unsupported/malformed output | No increase versus matched control |
| Family breadth | Improvement must occur across multiple held-out construction families |
| Adaptation scope | One specified limited treatment; no post-evaluation hyperparameter search |

Primary improvement is treatment minus control in exact four-cell square
accuracy, in percentage points. Each square is correct only if active/passive
forms preserve the same typed relation and both reversed forms correctly
exchange its arguments. Row accuracy is secondary: an increase in row accuracy
without primary square success is a primary-objective failure.

Report paired improvement separately for each seed. The family-clustered
interval must resample or otherwise account for construction-family clustering;
sentence rows and repeated name renderings are not independent observations.
The exact interval procedure, analysis seed, and treatment of the two matched
seeds must be frozen before fitting.

## Required values still pending

The proposal intentionally leaves the following choices unresolved rather than
inventing them. Each must be fixed in the registered experiment-specific
protocol before fitting.

| Required value | Status |
|---|---|
| Exact encoder adaptation method and trainable layer/parameter set | PENDING |
| Exact adaptation initialization, optimizer, schedule, updates, batch size, and precision | PENDING |
| Hard compute/resource ceiling | PENDING; derive from a short training-only runtime benchmark, not evaluation performance |
| Failure-stop limits | PENDING |
| Number of unseen names and name panels | PENDING |
| Operational definition/count for “multiple” improved construction families | PENDING |
| Familiar-retention scoring strata and paired analysis | PENDING |
| Family-clustered confidence-interval implementation and seed aggregation | PENDING |
| Exact teaching-world/family/name balance and minimum usable counts after audit | PENDING |

The training-only benchmark may estimate runtime and memory for the already
specified treatment/control on training material. It must not inspect or score
the future evaluation population, compare model quality, or select the better
model. The hard ceiling must be recorded before the experiment fit begins.

## Approval, registration, and execution gates

- Program-owner approval of this policy and its final numerical criteria: **PENDING**
- Chief/Library registration: **PENDING**
- Experiment-specific protocol and input/checkpoint freeze: **NOT CREATED**
- Independent evaluation population/reference freeze: **NOT CREATED**
- SSA-D09 training authorization: **NOT GRANTED**
- Protected-evaluation contact: **NOT AUTHORIZED**
- Operational promotion: **NOT AUTHORIZED**

No SSA-D09 fitting may begin until the policy is approved and registered, every
pending experimental value is resolved prospectively, the matched-arm design is
frozen, and all pre-fit integrity checks pass. Owner approval of this proposal
would not by itself substitute for Chief/Library registration or the
experiment-specific freeze.
