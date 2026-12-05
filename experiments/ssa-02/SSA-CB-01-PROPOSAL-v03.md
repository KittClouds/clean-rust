# SSA-CB-01: Prospective Plasticity Circuit Breaker

**Status:** PROPOSED — owner approval and Chief/Library registration pending  
**Effective date:** None  
**Revises:** v02 prospectively; v01 and v02 remain unchanged  
**SSA-D09:** NOT AUTHORIZED

This is a prospective policy and experiment-design proposal. It does not
authorize training, fresh qualification access, protected-evaluation access,
or operational promotion. The completed D02–D08-B work remains development
evidence only.

## Why consider one bounded plasticity test

The development record shows persistent held-out-construction weakness after
different frozen-readout and teaching interventions. It is sufficient to ask
whether one bounded encoder-adaptation package adds value beyond a newly
trained frozen control. It does not establish that LFM2.5 lacks role
information or that adaptation will work.

The diagnostic remains a **gold-span, synthetic TRUSTS binding task**. A
positive result would not qualify natural-language acquisition or repair
SSA-02's complete-world operational interface.

## Design-only precision simulation

`ssa-cb-01/design_precision_sim.py` simulates hypothetical paired exact-square
outcomes only. It reads no evaluation, prediction, or reference files. The
frozen output is `ssa-cb-01/PRECISION-SIM-RESULTS-v01.json` (1,200 simulated
datasets per condition; 499 whole-family bootstrap resamples per dataset).

The assumed data-generating conditions are explicit in the receipt: baseline
family accuracy Beta(6,12), two-seed family-effect variation, a broad +15 pp
or +20 pp effect, a sparse +15 pp effect in 20% of families, eight worlds per
family, and one versus four repeated name renderings. These are sensitivity
scenarios, not fitted estimates, power guarantees, or claims about evaluation
outcomes. The simulation does not model every possible crossed name/world
dependence; the actual evaluation analysis must keep those units inside the
construction-family cluster or choose a more conservative valid design.

Selected results:

| Families × name renderings/worlds | Hypothetical effect | Median family-bootstrap 95% CI | Both seeds positive | Full proposed gates |
|---|---:|---:|---:|---:|
| 16 × 1; 8 worlds/family | +15 pp, broad | [+9.94, +20.44] pp | 100% | 50.0% |
| 24 × 1; 8 worlds/family | +15 pp, broad | [+10.68, +19.53] pp | 100% | 49.4% |
| 16 × 4; 8 worlds/family | +15 pp, broad | [+11.16, +19.00] pp | 100% | 51.2% |
| 24 × 4; 8 worlds/family | +15 pp, broad | [+11.85, +18.27] pp | 100% | 49.4% |
| 16 × 4; 8 worlds/family | +20 pp, broad | [+16.02, +24.02] pp | 100% | 98.8% |
| 24 × 4; 8 worlds/family | +20 pp, broad | [+16.60, +23.38] pp | 100% | 99.6% |
| 24 × 4; 8 worlds/family | +15 pp concentrated in 20% | [+3.67, +24.87] pp | 100% | 0.08% |

The +15 pp criterion is a minimum worthwhile observed effect, not a null
hypothesis. Therefore a true effect exactly at +15 pp clears the point-estimate
threshold only about half the time. The interval narrows with more families;
that boundary behavior is expected. The breadth rule is important: the sparse
scenario often excludes zero in its pooled interval but almost never passes
the breadth requirement. Under the simulated null the complete gate never
passed in any condition.

**Recommendation:** use **24 held-out construction families** as the minimum,
not 16. Sixteen is not a precision guarantee; 24 narrows the simulated median
interval at the same within-family support. Register eight distinct semantic
worlds per family, crossed with four unseen name pairs per family (the same
four pairs render all eight worlds within that family). This is 32 squares per
family, 768 squares total, or 3,072 sentences per arm/seed. No evaluation
world or name pair may be reused across family clusters; all evaluation names
must be disjoint from training. This remains a design recommendation pending
owner and Chief approval.

## Statistical unit and decision rule

The independent inferential unit is one substantively distinct grammatical
construction family. Every arm, both seeds, each semantic world, all four
commuting-square cells, and every name rendering for that family travel
together in resampling. Rows, worlds, names, and square cells are not counted
as independent construction families.

For seed `s`, calculate the paired treatment-minus-frozen-control difference
in exact four-cell square rate, giving each construction family equal weight.
The aggregate improvement is the arithmetic mean of the two seed-specific
effects (seeds 101 and 211); report both seed effects separately. The paired
95% interval is a two-sided percentile bootstrap with 10,000 resamples of
whole family clusters, using one fixed, registered analysis seed. Each sampled
family carries both arms, both seeds, all worlds, and all name renderings; the
two seed effects are recomputed within that same resample and then averaged.
Proposed analysis seed: **20261019**. The evaluation-family roster/order and
bootstrap index stream are frozen before model fitting.

The proposed primary success rule requires all of:

1. Aggregate complete-square improvement is at least **+15 percentage points**.
2. Each prespecified seed-specific effect is positive.
3. The family-clustered 95% interval for the aggregate excludes zero.
4. At least **75% of held-out families** (round up; at least 18/24) have a
   positive family-specific mean paired effect across the two seeds.

Square exactness is primary. It requires all four cells to map to the correct
typed relation, preserve meaning under active/passive transformation, and
reverse both arguments under participant reversal. Row accuracy is secondary;
row gains without square gains fail the primary objective.

On a separate familiar-construction / fresh-world retention stratum, the
paired complete-square rate may not regress more than 5 pp versus the matched
control, averaged equally across seeds, and neither seed may regress by more
than 5 pp. In each evaluation stratum and for each seed, the treatment's
unsupported-or-malformed output count divided by the fixed number of cases may
not exceed the matched control's rate. All strata and denominators must be
fixed before model fitting.

## Construction-family and clustering audit

A family is a declared grammatical transformation/argument-realization
signature, not a new name, punctuation mark, discourse wrapper, or lexical
substitution of the same frame. For every proposed family, the freeze must
record its grammatical operation, agent and recipient realization, active /
passive mapping, role-order reversal, lexical roots and normalization, and
template/dependency signature. Active/passive and reversal realizations are
repeated cells within one family, not additional families.

Before scoring, Chief must independently approve the evaluation-family
taxonomy and verify:

- no family is counted solely because its surface template or names changed;
- lexical-root overlap and shared frame cues are reported as a matrix;
- active/passive and role-order balance is complete within each family;
- no semantic-world or name-pair identity is reused across evaluation-family
  clusters; reuse within one family is carried together in that cluster;
- train/evaluation family signatures, worlds, and names are disjoint.

For training, the same eight controlled semantic worlds may be crossed with
all 24 training families to match exposure; the freeze must report this reuse
explicitly. For evaluation, there is no cross-family world or name reuse under
the proposed family-only bootstrap. If the independent panel cannot honor that
rule, stop and have Chief register a cluster analysis that handles the
crossed dependence before freeze. The core `trust` predicate root is
necessarily shared across train and evaluation because this bounded experiment
targets TRUSTS role binding; predicate-lexical OOD is not claimed. Other
lexical-root overlap and family-specific cues must still be audited. Do not
relabel template IDs as independent families to satisfy the count.

## Training support and matched arms

Both arms receive a newly prepared, identical teaching set with at least 24
substantive training construction families × 8 semantic worlds per family.
That is at least 192 family-world combinations and 768 four-cell sentence
examples. Use a fixed gold-span interface and deterministic typed TRUSTS
targets. Freeze family definitions, names, examples, target compiler, and
source hashes before fitting. Existing D07/D08-B rows alone do not satisfy
this support floor.

The control is a **newly trained frozen-encoder head**, not the historical D07
checkpoint. For each seed, arms share the same base weights, readout
initialization, training rows, row order, batch schedule, labels, optimizer
steps, span interface, and fixed final checkpoint. There is no validation or
evaluation checkpoint selection.

## One proposed adaptation treatment

Use LFM2.5-Encoder-230M with its base weights frozen except LoRA rank 4,
alpha 8, dropout 0 on `q_proj` and `v_proj` in attention layers 10 and 12
(the final two full-attention blocks in the frozen local config). Initialize
the LoRA B matrices to zero and A with the fixed seeded Kaiming initializer.
This adds 28,672 adapter parameters. Both arms use the same ordered-pair
640-to-1 linear readout (641 parameters), fixed D05 projection basis, and
cross-entropy over the two candidate-role scores. Thus treatment has 29,313
trainable parameters versus 641 in the frozen control; this capacity
difference is part of the tested adaptation package, not a uniquely isolated
causal mechanism.

Proposed fixed fit dose: two seeds (101, 211), 512 AdamW updates per run,
batch size 16, no scheduler, no checkpoint selection. Head learning rate
0.02; LoRA learning rate 0.0001; weight decay 0.0001. Use bf16 autocast with
fp32 base weights and optimizer state. A deterministic shuffled-cycle row
order is shared across arms within seed. Stop on nonfinite loss, integrity
failure, hardware error, or a registered resource cap; do not restart with
new hyperparameters. These are proposed fit settings, not authorized training.

## Training-only resource benchmark

The short benchmark used only the existing D08-B TRAIN inputs, spans and
targets, with no evaluation/prediction/reference access and no saved model or
optimizer checkpoint. It executed two warm-up and eight timed updates on the
proposed LoRA path, batch 16, with sequences padded to a 64-token ceiling.
On an RTX 3080, measured p95 step time was **0.114773 s** and peak allocated
VRAM was **1,156.53 MiB**. The source benchmark and arithmetic corrections are
preserved under `ssa-cb-01/`.

Conservatively charge all four future runs (two treatment, two frozen) at the
treatment p95: 4 × 512 = 2,048 update-equivalents, projected 235.06 s. With a
1.5× runtime factor plus 600 s fixed overhead, propose a **953 s total hard
wall ceiling** for the four fits, a **4 GiB per-process peak allocation cap**,
and a **5 GiB free-VRAM preflight**. No run may exceed these. The benchmark is
length-capped at 64 tokens; the training-data freeze must enforce that cap and
report token-length distribution. The absolute calculation guard is 2,700 s;
the binding proposed ceiling is the smaller derived 953 s.

This is a resource estimate, not evidence that the dose is sufficient. Any
hardware, precision, batch, sequence-cap, optimizer, or training-set change
invalidates the estimate and requires a training-only re-benchmark before
owner approval. No quality metric from the short benchmark may be used to
select an arm or procedure.

## Evidence, approval, and execution gates

- D07/D08-B source support audit: complete; only TRAIN files and receipts read.
  The v02 audit verifies D07's sealed protocol and confirms it explicitly
  defines a family as an exact active/passive template pair, not a broad
  independent grammatical transformation.
- Design-only clustered precision simulation: complete; no evaluation
  predictions or references read.
- Resource benchmark: complete as an engineering measurement; no fit
  checkpoint written. v02's double-counted estimate is preserved and
  reconciled; v03 is the length-capped measurement.
- Matched runner: implemented and contract-tested with generated validator
  fixtures only. Its fit path requires an external owner + Chief registration
  receipt bound to the frozen TRAIN manifest and evaluation-freeze digest; it
  was not invoked.
- New 24 × 8 training corpus and substantive family taxonomy: **NOT BUILT**.
- Chief-owned independent evaluation freeze and registration: **PENDING**.
- Program-owner approval of this complete proposed contract: **PENDING**.
- SSA-D09 model fitting: **NOT AUTHORIZED**.
- Fresh or protected evaluation contact: **NOT AUTHORIZED**.
- Operational promotion: **NOT AUTHORIZED**.

Only after owner approval, Chief/Library registration, a source-complete
training freeze, and an independent evaluation freeze may the four matched
fits start. The absence of prior registration is not repaired retroactively;
the proposed policy remains prospective.
