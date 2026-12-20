# GEN-04 H2 Power Engineering v02 — evidence report

**Disposition for dual-scientist review:** `VALID_BUT_UNDERPOWERED` as a
mathematical candidate; **recommend the descriptive-H2 amendment for the
currently frozen study**, subject to independent review. No tested world total
from 120 through 1,200 satisfies the preregistered H2 power gates.

**Authority used:** synthetic-only research and experimental design. No
prospective observations, frozen forecast bodies, contender tuning, protected
panels, canonical executable changes, or production integration were used.
This report is not authorization for GEN-04 prospective execution.

## Decision in one paragraph

The separately versioned paired variational IUT has a defensible exact-real
statistical argument under its stated independent-cluster, with-replacement,
stratified sampling model. The confidence-bound construction retains the
original lower-tail `CVaR_0.20` contrast and does not spend multiplicity across
the nuisance-threshold continuum. Synthetic qualification showed conservative
null behavior and full observed interval coverage, but the method had zero
observed H2 superiority power at every tested sample size—including 1,200
worlds for both `+0.032` and `+0.0442`. It also never recognized equivalence
even at a true zero effect. Thus it is not practically useful for the frozen
population sizes. Preserve the CVaR estimand and all frozen forecasts, but do
not make a confirmatory H2 claim under this design; a descriptive-H2 protocol
amendment is the defensible current recommendation. The amendment requires
dual-scientist review and separate Owner authorization.

## What was frozen and tested

The candidate is isolated in this directory and does not replace the earlier
`h2-feasibility-v01` Branch B record or the preserved V02.2 wild-bootstrap
candidate. Those historical results and failure fixtures remain unchanged.
The V02.1 canonical `stats_lock.rs` SHA-256 remained
`17D0FA92048487C50078C8509605C5B8ECD115AE7D60CC442949B81D66FA626F`; the
preserved V02.2 candidate source remained
`C7803E78E0541FEF5D1B67EBACC18D25A024FB711EBE55E1E4A8E67722865848`.

Before fresh qualification, the candidate, synthetic population contract,
effect grid, sampling weights, random seeds, 2,000 repetitions per fixture,
Wilson screens, power gates, and decision rule were frozen in
`PREREGISTRATION.md` and recorded in `FREEZE_RECEIPT.md`. The main qualification
contains 420 rows: 285 H2 and 135 H1 rows, each with 2,000 independent Monte
Carlo datasets. That is 840,000 datasets across world totals
`{120, 300, 600, 900, 1,200}`.

The main output omitted the exact H2 equivalence-margin boundaries required by
the preregistration. The candidate was not changed. A separately frozen,
additive boundary supplement then tested `Delta = -0.015` and `+0.015` over
three primary marginal families, three pairings, five world totals, and 2,000
replicates per fixture: 90 rows / 180,000 more datasets. It is a targeted
qualification supplement, not an untouched holdout. Both original outputs
remain intact.

## Candidate and inferential argument

For lower-tail reward `X` in `[0,1]`, the Rockafellar–Uryasev representation is
`CVaR_α(X) = sup_t E[t - (t-X)_+/α]`, with `α=0.20`. The candidate fixes
`η_G=η_P=0.30` using development data and defines

`m(t) = E[ψ(G,η_G) - ψ(P,t)]`.

Because a fixed-threshold utility cannot exceed the supremum for G, while the
P supremum is at least every `P` threshold,
`inf_t m(t) <= CVaR_0.20(G)-CVaR_0.20(P)`. Under the composite null
`Delta_H2 <= d`, some fixed threshold therefore has `m(t) <= d`. The test
rejects only if a one-sided lower confidence bound exceeds `d` for every
`t in [0,1]`. Rejection is consequently contained in rejection at that fixed
null-witness threshold. This is an intersection–union test; it does not require
a Bonferroni correction over thresholds. The claim-level H1/H2 Holm procedure
remains separate and unchanged.

For each fixed threshold, paired world-level outcomes are bounded and inference
uses the with-replacement stratified empirical Bernstein bound (SEBB), with
cell-specific biased sample variances and the exact `1/18` cell weights.
The cluster is the independent unit: within-world G/P dependence is retained;
queries inside a world are not treated as replicates. H1 is separately
evaluated with the scalar stratified SEBB for its paired `POOLED-ORD` mean
contrast. No cross-fit or betting extension was used: none was needed to state
the candidate's validity argument, and no justified extension had been
qualified.

For the continuous threshold, the implementation partitions at all observed
opposite-arm utility knots plus deterministic `1/256` cuts. Within each
knot-free segment the empirical mean is affine and the within-cell biased
variance is a convex quadratic; the routine uses the minimum endpoint mean,
maximum endpoint variance, and right-end support width to form a conservative
segment lower enclosure. It takes the minimum over all segments. The cuts
tighten enclosures; they are not treated as a finite threshold test grid.

**Numerical qualification limit:** the continuum enclosure is justified
analytically in exact arithmetic, but the implementation uses binary64
arithmetic and a fixed 64-epsilon guard rather than directed-rounding interval
arithmetic or a machine-checked floating-point error proof. Accordingly, the
claim is an analytic continuous-interval enclosure with conservative
floating-point guards, not a formally machine-certified numerical proof. This
is an independent-review item. It does not rescue the failed power gates.

The RU identity underpins the auxiliary-threshold construction; the stratified
bound is based on Theorem 4.5 for with-replacement sampling; and the IUT
combination principle preserves component-test level when all component tests
must reject. See the primary sources linked at the end of this report.

## Population weights and sampling assumptions

The synthetic candidate makes the formerly unspecified novelty mixture
explicit: six G-axis strata crossed with N1/N2/N3, each cell carrying target
weight `1/18`. World allocations are balanced within each G stratum and across
novelty tiers (cell sizes differ by at most one when indivisible). This fully
defines the candidate's synthetic target population; it is **not** a silent
change to the V02.1 lock. The existing lock does not state the target weights
for N1/N2/N3, so a prospective confirmatory analysis still needs a
dual-scientist-approved protocol amendment fixing those weights before
sampling.

The SEBB specialization assumes independent world clusters sampled with
replacement within every declared cell. One world supplies one paired G/P
cluster outcome; arbitrary dependence inside that pair is allowed. There must
be at least two independent clusters per cell. A finite fixed cohort sampled
without replacement is outside this candidate and needs a bound and frame
assumptions matched to its design.

For any later cohort construction, the custodian must freeze: the six G-stratum
definitions; N1/N2/N3 definitions and target weights; world IDs and cell
assignments; the independent-world sampling frame and with-replacement
mechanism (or a separately justified finite-population design); paired outcome
construction; seed and generation code; duplicate-world controls; and a rule
that aggregates within-world queries before analysis. Cohort counts cannot be
made independent by splitting queries from the same world.

## Qualification results

Each fixture has 2,000 Monte Carlo repetitions. A zero rate has two-sided 95%
Wilson interval `[0, 0.001917]`; all-success coverage has Wilson interval
`[0.998083, 1]`. Reported zeroes are observed Monte Carlo rates, not proof of
zero underlying error.

| Worlds | H2 mean 95% CI width (min–max across fixtures) | H1 mean 95% CI width | H2 power at `+0.032` | H2 power at `+0.0442` | H1 power at `+0.06` |
|---:|---:|---:|---:|---:|---:|
| 120 | 1.998 (1.977–2.000) | 1.258 | 0/2,000 in every primary family/pairing | 0/2,000 in every primary family/pairing | 0/2,000 in every fixture |
| 300 | 1.145 (0.831–1.439) | 0.543 | 0/2,000 in every primary family/pairing | 0/2,000 in every primary family/pairing | 0/2,000 in every fixture |
| 600 | 0.655 (0.452–0.966) | 0.306 | 0/2,000 in every primary family/pairing | 0/2,000 in every primary family/pairing | 0/2,000 in every fixture |
| 900 | 0.490 (0.328–0.807) | 0.225 | 0/2,000 in every primary family/pairing | 0/2,000 in every primary family/pairing | 0/2,000 in every fixture |
| 1,200 | 0.406 (0.265–0.726) | 0.184 | 0/2,000 in every primary family/pairing | 0/2,000 in every primary family/pairing | 0/2,000 in two pairings; 4/2,000 (0.2%) under negative pairing |

For H2, the gate requires a Wilson lower bound of at least 0.50 at `+0.032`
and at least 0.80 at `+0.0442` in **every** primary family/coupling. Instead,
every one of the 45 fixtures at each effect across five N values has 0/2,000
successes (Wilson lower 0, upper 0.001917). Sensitivity at `+0.0228` is also
0/2,000 throughout. Thus no sample size in the tested frontier qualifies.

**Type-I and interval coverage:** Across six H2 equal-CVaR null families and
the strict `-0.032` effect, every tested pairing and N had 0/2,000 false
superiority calls at both `.05` and `.025`; each fixture's Wilson upper limit
is 0.001917. H1's exact-zero and negative-effect fixtures likewise had no
observed false superiority calls at either level. Every main-run H1 and H2
95% interval covered the known synthetic contrast in all 2,000 repetitions
per fixture (Wilson lower 0.998083). The supplement also covered the true
contrast in all 2,000 repetitions at both exact equivalence boundaries in all
90 fixtures (same Wilson lower). Simulation supports the stated validity
screens but is not a mathematical proof; validity still depends on theorem
assumptions and the numerical qualification limit above.

**MID inference:** At the exact MID boundaries (`H2 Delta=+0.030`, `H1
Delta=+0.050`), no false MID declarations occurred in any tested fixture at
`.05` or `.025` (per-fixture Wilson upper 0.001917). The procedure showed no
useful power just above those thresholds: H2 `+0.032` remained 0/2,000 in
every family/pairing/N cell; H1 `+0.060` produced only four calls in the
negative-pairing, N=1,200 fixture and none in its other two pairings. The H1
candidate is valid-screened but also practically underpowered.

**Equivalence:** The additive H2 exact-boundary supplement had 0 equivalence
calls at both `-0.015` and `+0.015` for the `.05` TOST and conservative `.025`
version, in all 45 fixtures per side (each Wilson upper 0.001917). There were
also 0 equivalence calls at true equality in every H2 fixture in the main run
and every H1 true-zero fixture. This is a low false-equivalence rate produced
by extremely wide intervals, not useful evidence of equivalence. No conclusion
of equivalence may be drawn from the failed superiority tests.

The candidate's H1/H2 claim-level Holm procedure was not simulated as a joint
family of co-primary claims. Its planned control relies on valid marginal
p-values plus the existing Holm step; the synthetic screens test the marginal
procedures separately. The two endpoint families still require independent
scientist review of the implementation and the frozen Holm mapping before any
confirmatory use.

## Computation and containment

The main release qualification reports 75.850406 seconds and processes
840,000 datasets, corresponding to about 524.16 million paired world rows
across the five N values. The additive boundary supplement processes 180,000
datasets / about 112.32 million paired world rows; its driver did not record
wall-clock duration. The release executable is 266,240 bytes for the main
runner; the supplement executable is 212,992 bytes. Rust 1.96.0 was used, with
release artifacts directed to
`D:\phoenix-target-overgraph\gen04-h2-power-v02\release\` (the configured
G: target mapping). Unit tests passed 11/11 for the main candidate before its
freeze and 9/9 focused shared math/DGP tests for the supplement before its
run. The final combined test pass is recorded in the evidence index.

No model or contender was modified or optimized. No prospective observations
or forecast contents were opened or consumed. The canonical V02.1 and
preserved V02.2 source hashes were checked after the runs and match their
frozen identities.

## Implications and next decision

1. **Do not select a population size from this frontier:** none of 120, 300,
   600, 900, or 1,200 satisfies the preregistered power gates. Do not
   extrapolate a passing N beyond 1,200 from these results.
2. **Keep the scientific estimand:** if H2 is amended to descriptive status,
   retain `CVaR_0.20(GEN)-CVaR_0.20(POOLED)` as the reported endpoint and keep
   the forecast adjudication process distinct from a confirmatory claim.
3. **Keep frozen forecasts immutable:** their bodies were not accessed, changed,
   or tested here. This evidence neither confirms nor refutes any forecast.
   The original N=120 protocol remains unable to support a practically useful
   confirmatory claim under this candidate. Any change in claim status must be
   prospective in the protocol and approved by both scientists and the Owner;
   do not retroactively relabel forecasts.
4. **Before any future confirmatory design:** resolve the novelty-tier target
   weights; independently audit the SEBB formula specialization and continuous
   threshold enclosure, including floating-point rounding; and if a new
   variance-adaptive or betting candidate is proposed, freeze it as a new
   generation and qualify it on fresh synthetic seeds. Do not weaken power or
   coverage gates after seeing these outputs.
5. **Current recommendation:** adopt Branch C's operational outcome—an
   explicit descriptive-H2 amendment recommendation—while recording the v02
   procedure as statistically plausible but invalidated for practical use by
   the power frontier. Preserve this package for dual-scientist review; no
   automatic progression to GEN-04 execution.

## References

- Rockafellar & Uryasev, *Optimization of Conditional Value-at-Risk* (variational
  representation): [paper](https://sites.math.washington.edu/~rtr/papers/rtr179-CVaR1.pdf).
- Burgess & Chapman, *Approximating the Shapley Value Using Stratified Empirical
  Bernstein Sampling*, Theorem 4.5 (SEBB):
  [IJCAI paper](https://www.ijcai.org/proceedings/2021/0011.pdf).
- Berger & Hsu, *Bioequivalence Trials, Intersection-Union Tests, and
  Equivalence Confidence Sets*, Theorem 1 (level preservation when all component
  nulls must be rejected):
  [Statistical Science paper](https://www.public.asu.edu/~rlberge1/papers/statsci96.pdf).
